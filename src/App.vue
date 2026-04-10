<script setup>
import { ref, onMounted, computed, watch } from 'vue';

// --- State ---
// RPC Settings
const rpcNodeUrl = ref('https://nile.trongrid.io'); // Default to Nile Testnet
const rpcConnected = ref(false);
const rpcError = ref('');

// Contract Settings
const defaultContractAddress = ref('TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf'); // Default TRC20 Contract
const contractAddress = ref('TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf'); // Default TRC20 Contract

const wallet = ref({
  address: 'TYwF94T4HdXtzqMCrnbHL97cLUd2tS5tBy',
  privateKey: '1F94F30BDF0CE4B2F0A52C52242100FF2A856956C79CF5A708ED341A1E0BFD6F'
});
const walletBalance = ref('0');
const tokenBalance = ref('0');
const walletError = ref('');

// Transaction
const toAddress = ref('THtpe972P75x3ZRMcUtG5fCCvpn4HMeKV9');
const amount = ref('10'); // 10 TRX/USDT
const isTrc20 = ref(false); // Toggle between TRX and TRC20 transfer
const signedTransaction = ref(null);
const txError = ref('');
const txSuccess = ref('');

// UI state
const isLoading = ref(false);

// --- TronWeb Instance ---
let tronWeb = null;

// Initialize TronWeb with the current RPC Node
const initTronWeb = () => {
  rpcError.value = '';
  try {
    // If we have a wallet, use its private key, otherwise create generic instance
    const privateKey = wallet.value ? wallet.value.privateKey : '01'; 
    
    const TronWebClass = window.TronWeb.TronWeb || window.TronWeb;
    tronWeb = new TronWebClass({
      fullHost: rpcNodeUrl.value,
      privateKey: privateKey,
    });
    
    rpcConnected.value = true;
    console.log('TronWeb initialized with URL:', rpcNodeUrl.value);
  } catch (err) {
    rpcConnected.value = false;
    rpcError.value = err.message || 'Failed to initialize TronWeb';
    console.error(err);
  }
};

// Re-init when URL changes
watch(rpcNodeUrl, () => {
  initTronWeb();
});

onMounted(() => {
  // Check if TronWeb is loaded from CDN
  const checkTronWeb = setInterval(() => {
    if (window.TronWeb) {
      clearInterval(checkTronWeb);
      initTronWeb();
    }
  }, 100);
});

// --- Actions ---

// 1. Create Wallet
const createWallet = async () => {
  if (!tronWeb) initTronWeb();
  isLoading.value = true;
  walletError.value = '';
  try {
    const account = await tronWeb.createAccount();
    wallet.value = {
      address: account.address.base58,
      privateKey: account.privateKey,
      publicKey: account.publicKey
    };
    // Re-init tronweb with this new private key to allow signing
    initTronWeb(); 
    
    // Reset balances
    walletBalance.value = '0';
    tokenBalance.value = '0';
  } catch (error) {
    walletError.value = 'Failed to create wallet: ' + error.message;
  } finally {
    isLoading.value = false;
  }
};

// 2. Query Balance
const queryBalance = async () => {
  if (!tronWeb || !wallet.value) {
    walletError.value = "Please create a wallet first.";
    return;
  }
  
  isLoading.value = true;
  walletError.value = '';
  
  try {
    // Query TRX balance
    const balanceSun = await tronWeb.trx.getBalance(wallet.value.address);
    walletBalance.value = tronWeb.fromSun(balanceSun);
    
    // Query TRC20 Smart Contract Balance (if address provided)
    if (contractAddress.value) {
      try {
        const contract = await tronWeb.contract().at(contractAddress.value);
        // Standard ERC20/TRC20 balanceOf
        const balance = await contract.balanceOf(wallet.value.address).call();
        // Assuming 6 decimals like USDT, but ideally we query decimals
        let decimals = 6;
        try {
           decimals = Number(await contract.decimals().call());
        } catch(e) { /* ignore */ }
        
        tokenBalance.value = (Number(balance.toString()) / Math.pow(10, decimals)).toString();
      } catch (e) {
        console.error("Contract Error:", e);
        tokenBalance.value = "Error/Not Found";
      }
    }
  } catch (error) {
    walletError.value = 'Failed to query balance: ' + error.message;
  } finally {
    isLoading.value = false;
  }
};

// 3. Build & Sign Transaction
const buildTransaction = async () => {
  txError.value = '';
  txSuccess.value = '';
  signedTransaction.value = null;
  
  if (!tronWeb || !wallet.value) {
    txError.value = "Please create a wallet first.";
    return;
  }
  
  if (!toAddress.value || !amount.value) {
    txError.value = "Please provide destination address and amount.";
    return;
  }
  
  isLoading.value = true;
  
  try {
    let unSignedTx;
    
    if (isTrc20.value && contractAddress.value) {
      // Build TRC20 Token Transfer
      const contract = await tronWeb.contract().at(contractAddress.value);
      let decimals = 6;
      try { decimals = Number(await contract.decimals().call()); } catch(e) {}
      
      const tokenAmount = Math.floor(Number(amount.value) * Math.pow(10, decimals)).toString();
      
      // Build transaction object
      const options = {
        feeLimit: 100000000,
        callValue: 0
      };
      
      const parameter = [
        { type: 'address', value: toAddress.value },
        { type: 'uint256', value: tokenAmount }
      ];
      
      const transactionObj = await tronWeb.transactionBuilder.triggerSmartContract(
        contractAddress.value,
        'transfer(address,uint256)',
        options,
        parameter,
        wallet.value.address
      );
      
      unSignedTx = transactionObj.transaction;
      
    } else {
      // Build native TRX Transfer
      const amountSun = tronWeb.toSun(amount.value);
      unSignedTx = await tronWeb.transactionBuilder.sendTrx(
        toAddress.value,
        amountSun,
        wallet.value.address
      );
    }
    
    // Sign the transaction locally
    signedTransaction.value = await tronWeb.trx.sign(unSignedTx, wallet.value.privateKey);
    
  } catch (error) {
    console.error(error);
    txError.value = 'Failed to build/sign transaction: ' + (error.message || String(error));
  } finally {
    isLoading.value = false;
  }
};

// 4. Send Transaction
const sendTransaction = async () => {
  txError.value = '';
  txSuccess.value = '';
  
  if (!signedTransaction.value) {
    txError.value = "Please build and sign the transaction first.";
    return;
  }
  
  isLoading.value = true;
  
  try {
    const receipt = await tronWeb.trx.sendRawTransaction(signedTransaction.value);
    
    if (receipt.result) {
      txSuccess.value = 'Transaction Sent successfully! TXID: ' + receipt.txid;
      // Clear signed tx to prevent double spending
      signedTransaction.value = null; 
      
      // Refresh balances after a short delay
      setTimeout(queryBalance, 3000);
    } else {
       txError.value = 'Transaction failed to broadcast: ' + (receipt.message ? tronWeb.toUtf8(receipt.message) : JSON.stringify(receipt));
    }
    
  } catch (error) {
    txError.value = 'Failed to send transaction: ' + error.message;
  } finally {
    isLoading.value = false;
  }
};

// Utility
const copyToClipboard = (text, type = 'Address') => {
  navigator.clipboard.writeText(text);
  alert(`${type} copied to clipboard!`);
};
</script>

<template>
  <div class="container" style="max-width: 1000px; margin: 0 auto; padding: 2rem;">
    
    <div style="text-align: center; margin-bottom: 3rem;">
      <h1 style="background: var(--tron-gradient); -webkit-background-clip: text; -webkit-text-fill-color: transparent; display: inline-block;">TRON ToolKit</h1>
      <p class="text-muted mt-sm">A complete toolkit for TRON blockchain interactions</p>
    </div>

    <!-- Section 1: RPC Configuration -->
    <div class="card mb-lg">
      <div class="card-header">
        <div class="icon">🌍</div>
        <h2>RPC Node Configuration</h2>
        <div style="margin-left: auto; display: flex; align-items: center; gap: 0.5rem;">
          <span class="status-dot" :class="rpcConnected ? 'connected' : 'disconnected'"></span>
          <span class="text-muted" style="font-size: 0.8rem;">{{ rpcConnected ? 'Connected' : 'Disconnected' }}</span>
        </div>
      </div>
      
      <div class="form-group flex justify-between gap-md" style="align-items: flex-end;">
        <div style="flex: 1;">
          <label for="rpc">RPC Node URL</label>
          <input id="rpc" v-model="rpcNodeUrl" type="text" placeholder="https://api.trongrid.io" />
        </div>
      </div>
      
      <div v-if="rpcError" class="alert alert-danger mt-md">
        {{ rpcError }}
      </div>
    </div>

    <div style="display: grid; grid-template-columns: 1fr 1fr; gap: 1.5rem; margin-bottom: 1.5rem;">
      
      <!-- Section 2: Wallet -->
      <div class="card">
        <div class="card-header">
          <div class="icon">👛</div>
          <h2>Wallet</h2>
        </div>
        
        <button class="btn btn-primary btn-block mb-md" @click="createWallet" :disabled="isLoading">
          <span v-if="isLoading" class="spinner"></span>
          Create New Wallet
        </button>
        
        <div v-if="wallet" style="margin-top: 1.5rem;">
          <div class="data-row">
            <span class="data-label">Address</span>
            <div class="flex items-center gap-sm" style="max-width: 70%;">
              <span class="data-value">{{ wallet.address.substring(0, 8) }}...{{ wallet.address.substring(wallet.address.length - 8) }}</span>
              <button class="copy-btn" @click="copyToClipboard(wallet.address)">Copy</button>
            </div>
          </div>
          <div class="data-row">
            <span class="data-label">Private Key</span>
            <div class="flex items-center gap-sm" style="max-width: 70%;">
              <span class="data-value" style="filter: blur(4px); transition: filter 0.3s;" onmouseover="this.style.filter='none'" onmouseout="this.style.filter='blur(4px)'">
                {{ wallet.privateKey }}
              </span>
              <button class="copy-btn" @click="copyToClipboard(wallet.privateKey, 'Private Key')">Copy</button>
            </div>
          </div>
        </div>
      </div>

      <!-- Section 3: Balances -->
      <div class="card">
        <div class="card-header">
          <div class="icon">💰</div>
          <h2>Balances</h2>
        </div>
        
        <div class="form-group mb-sm">
          <label>TRC20 Contract Address (e.g. USDT)</label>
          <input v-model="contractAddress" type="text" placeholder="Contract address (Base58)" />
        </div>
        
        <button class="btn btn-success btn-block mb-md" @click="queryBalance" :disabled="isLoading || !wallet">
          <span v-if="isLoading && wallet" class="spinner"></span>
          Query Balances
        </button>
        
        <div v-if="walletError" class="alert alert-danger mb-md">
          {{ walletError }}
        </div>
        
        <div v-if="wallet" class="mt-md" style="background: rgba(0,0,0,0.2); padding: 1rem; border-radius: 8px;">
          <div class="data-row" style="border-color: rgba(255,255,255,0.05);">
            <span class="data-label">TRX Balance</span>
            <span class="data-value highlight">{{ walletBalance }} <span style="font-size: 0.7em; color: var(--text-muted)">TRX</span></span>
          </div>
          <div class="data-row" style="border: none;">
            <span class="data-label">TRC20 Token</span>
            <span class="data-value highlight" style="color: var(--success)">{{ tokenBalance }}</span>
          </div>
        </div>
      </div>
      
    </div>

    <!-- Section 4: Transaction Builder -->
    <div class="card">
      <div class="card-header">
        <div class="icon">⚡</div>
        <h2>Transaction Builder</h2>
      </div>
      
      <div class="form-group">
        <label>Transfer Type</label>
        <div style="display: flex; gap: 1rem; margin-top: 0.5rem; margin-bottom: 1rem;">
          <label style="display: flex; align-items: center; gap: 0.5rem; cursor: pointer; text-transform: none;">
            <input type="radio" :value="false" v-model="isTrc20" /> Native TRX
          </label>
          <label style="display: flex; align-items: center; gap: 0.5rem; cursor: pointer; text-transform: none;">
            <input type="radio" :value="true" v-model="isTrc20" /> TRC20 Token
          </label>
        </div>
      </div>
      
      <div style="display: grid; grid-template-columns: 2fr 1fr; gap: 1rem;" class="mb-lg">
        <div class="form-group mb-0">
          <label>Receiving Wallet Address</label>
          <input v-model="toAddress" type="text" placeholder="TRON Address (Base58)" />
        </div>
        <div class="form-group mb-0">
          <label>Amount {{ isTrc20 ? '' : '(TRX)' }}</label>
          <input v-model="amount" type="number" placeholder="0.00" step="any" min="0" />
        </div>
      </div>
      
      <div class="flex gap-md mb-lg">
        <button class="btn btn-warning flex-1" style="flex: 1;" @click="buildTransaction" :disabled="isLoading">
          <span v-if="isLoading && !signedTransaction" class="spinner"></span>
          Build & Sign Transaction
        </button>
        <button class="btn btn-tron flex-1" style="flex: 1;" @click="sendTransaction" :disabled="isLoading || !signedTransaction">
          <span v-if="isLoading && signedTransaction" class="spinner"></span>
          Broadcast to TRON Network
        </button>
      </div>
      
      <!-- Transaction Alerts -->
      <div v-if="txError" class="alert alert-danger">
        {{ txError }}
      </div>
      <div v-if="txSuccess" class="alert alert-success">
        {{ txSuccess }}
      </div>
      
      <!-- Signed Data Display -->
      <div v-if="signedTransaction" class="mt-lg">
        <div class="flex justify-between items-center mb-sm">
          <label style="margin: 0; color: var(--warning);">Signed Transaction Hex Data (Ready to broadcast)</label>
          <span class="badge badge-success">Signed</span>
        </div>
        <div class="code-block">
          {{ JSON.stringify(signedTransaction, null, 2) }}
        </div>
      </div>
      
    </div>
    
  </div>
</template>

<style scoped>
/* Scoped overrides if needed */
</style>
