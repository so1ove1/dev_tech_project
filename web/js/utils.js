export const wallet = { provider: null, app: null, account: '', support: '', credit: 0n, now: 0 };
export const State = {
  Open: 0,
  Working: 1,
  Review: 2,
  AwaitingResponse: 3,
  Revising: 4,
  Disputed: 5,
  Completed: 6,
  Cancelled: 7,
  Resolved: 8
};
export const states = {
  [State.Open]: 'Открыт',
  [State.Working]: 'В работе',
  [State.Review]: 'На проверке',
  [State.AwaitingResponse]: 'Ожидает ответа',
  [State.Revising]: 'На доработке',
  [State.Disputed]: 'Спор',
  [State.Completed]: 'Завершён',
  [State.Cancelled]: 'Отменён',
  [State.Resolved]: 'Спор разрешён'
};
const errors = {
  OrderNotFound: 'Заказ не найден.',
  WrongState: 'Действие недоступно в текущем статусе заказа.',
  Unauthorized: 'У этого аккаунта нет права на действие.',
  InvalidSupport: 'Адрес поддержки не может быть нулевым.',
  EmptyText: 'Заполните обязательные поля.',
  InvalidDeadline: 'Укажите будущий срок выполнения.',
  InvalidAmount: 'Проверьте сумму заказа или распределения.',
  ReviewEnded: 'Проверка закончилась. Новые замечания и споры недоступны.',
  ReviewNotEnded: 'Проверка ещё не закончилась.',
  NothingToWithdraw: 'Нет начислений для вывода.',
  TransferFailed: 'Перевод отклонён. Начисление сохранено.',
  ReentrantCall: 'Вывод средств уже выполняется.',
  SupportCannotTrade: 'Поддержка не создаёт и не берёт заказы.',
  CannotTakeOwnOrder: 'Нельзя взять собственный заказ.'
};
export let config;
let pageChanged;
let busy = false;

export function date(value) {
  return new Date(Number(value) * 1000).toLocaleString('ru-RU');
}

export function money(value) {
  return `${window.ethers.formatEther(value)} ETH`;
}

export function safeUrl(value) {
  try {
    const url = new URL(value);
    if (url.protocol === 'http:' || url.protocol === 'https:') return url.href;
  } catch {}
  return null;
}

export function deadline(order) {
  const state = Number(order.state);
  if (state === State.Disputed) return 'Идёт спор';
  if ([State.Completed, State.Cancelled, State.Resolved].includes(state)) return 'Расчёт завершён';
  if (state === State.Review && wallet.now >= Number(order.reviewEnd)) return 'Проверка прошла';
  let label = 'Выполнить до';
  let end = order.workEnd;
  if (state === State.Review) {
    label = 'Проверка до';
    end = order.reviewEnd;
  }
  if (state === State.AwaitingResponse) {
    label = 'Ответ до';
    end = order.responseEnd;
  }
  if (state === State.Revising) {
    label = 'Доработка до';
    end = order.revisionEnd;
  }
  return `${label}: ${date(end)}`;
}

export function permissions(order) {
  function same(address) {
    return Boolean(wallet.account) && address.toLowerCase() === wallet.account.toLowerCase();
  }
  const client = same(order.client);
  const worker = same(order.freelancer);
  const state = Number(order.state);
  const review = state === State.Review && wallet.now < Number(order.reviewEnd);
  return {
    take: state === State.Open && Boolean(wallet.account) && !client && !same(wallet.support),
    cancel: state === State.Open && client,
    submit: worker && (state === State.Working || state === State.Revising),
    accept: client && [State.Review, State.AwaitingResponse, State.Revising].includes(state),
    claim: worker && state === State.Review && wallet.now >= Number(order.reviewEnd),
    request: client && review,
    respond: worker && state === State.AwaitingResponse,
    dispute: (client || worker) && ([State.Working, State.AwaitingResponse, State.Revising].includes(state) || review),
    statement: (client || worker) && state === State.Disputed,
    resolve: same(wallet.support) && state === State.Disputed
  };
}

export function showMessage(text, type = 'info') {
  const notice = document.getElementById('notice');
  notice.className = `alert alert-${type}`;
  notice.textContent = text;
  notice.hidden = false;
}

export class InputError extends Error {}

function errorMessage(error) {
  if (error instanceof InputError) return error.message;

  let rpcError = null;
  if (error.info) rpcError = error.info.error;
  if (error.code === 'ACTION_REJECTED' || error.code === 4001 || (rpcError && rpcError.code === 4001)) {
    return 'Вы отменили действие в кошельке.';
  }
  if (error.code === 'INSUFFICIENT_FUNDS') return 'Недостаточно ETH для суммы и комиссии.';
  if (error.revert && errors[error.revert.name]) return errors[error.revert.name];

  let data = error.data;
  if (!data && rpcError) data = rpcError.data;
  if (data && typeof data === 'object') data = data.data;
  if (wallet.app && typeof data === 'string') {
    try {
      const parsed = wallet.app.interface.parseError(data);
      if (parsed && errors[parsed.name]) return errors[parsed.name];
    } catch {}
  }
  return 'Не удалось выполнить действие. Проверьте сеть и данные.';
}


export function showError(error) {
  showMessage(errorMessage(error), 'danger');
}

function updateHeader() {
  const address = document.getElementById('account');
  address.textContent = 'Кошелёк не подключён';
  if (wallet.account) address.textContent = `${wallet.account.slice(0, 6)}...${wallet.account.slice(-4)}`;
  address.title = wallet.account;
  document.getElementById('credit').textContent = 'К выводу: не подключено';
  if (wallet.account) document.getElementById('credit').textContent = `К выводу: ${money(wallet.credit)}`;
  document.getElementById('withdraw').disabled = busy || !wallet.account || !wallet.app || wallet.credit === 0n;
  const connect = document.getElementById('connect');
  connect.disabled = busy;
  connect.textContent = 'Подключить MetaMask';
  if (wallet.account) connect.textContent = 'Сменить аккаунт';
  const buttons = document.querySelectorAll('[data-write]');
  for (const button of buttons) {
    button.disabled = busy || !wallet.account || !wallet.app;
  }
}

function clearWallet() {
  wallet.app = null;
  wallet.account = '';
  wallet.support = '';
  wallet.credit = 0n;
  document.getElementById('network').textContent = 'Сеть не выбрана';
  updateHeader();
}

async function connectWallet() {
  clearWallet();
  try {
    let provider = wallet.provider;
    if (window.ethereum) {
      provider = new window.ethers.BrowserProvider(window.ethereum);
    }
    const network = await provider.getNetwork();
    if (Number(network.chainId) !== 31337) throw new InputError(`Выберите Anvil 31337 с RPC ${config.rpc}.`);
    const code = await provider.getCode(config.address);
    if (code === '0x') throw new InputError('Контракт не найден в выбранной сети.');
    let account = '';
    if (window.ethereum) {
      const accounts = await provider.send('eth_accounts', []);
      if (accounts.length > 0) account = accounts[0];
    }
    const app = new window.ethers.Contract(config.address, config.abi, provider);
    const support = await app.support();
    let credit = 0n;
    if (account) credit = await app.credits(account);
    const block = await provider.getBlock('latest');
    wallet.provider = provider;
    wallet.app = app;
    wallet.account = account;
    wallet.support = support;
    wallet.credit = credit;
    wallet.now = block.timestamp;
    document.getElementById('network').textContent = `Сеть ${network.chainId}`;
    updateHeader();
    await pageChanged();
    return true;
  } catch (error) {
    clearWallet();
    await pageChanged();
    showError(error);
    return false;
  }
}

function refreshWallet() {
  if (!busy) document.getElementById('notice').hidden = true;
  connectWallet();
}

async function requestAccount() {
  if (!window.ethereum) {
    showMessage('Установите MetaMask для выполнения действий.', 'warning');
    return;
  }
  try {
    await window.ethereum.request({
      method: 'wallet_requestPermissions',
      params: [{ eth_accounts: {} }]
    });
    document.getElementById('notice').hidden = true;
    await connectWallet();
  } catch (error) {
    showError(error);
  }
}

export async function transact(send) {
  if (busy) return null;
  busy = true;
  updateHeader();
  let tx;
  try {
    if (!wallet.account || !window.ethereum || !wallet.app) throw new InputError('Подключите MetaMask.');
    const account = wallet.account;
    const contract = wallet.app;
    const provider = wallet.provider;
    const network = await provider.getNetwork();
    if (Number(network.chainId) !== 31337) throw new InputError('Выберите локальную сеть Anvil 31337.');
    const signer = await provider.getSigner(account);
    const app = contract.connect(signer);
    showMessage('Подтвердите действие в MetaMask.');
    tx = await send(app);
    showMessage(`Транзакция отправлена: ${tx.hash}`);
    const receipt = await tx.wait();
    const updated = await connectWallet();
    const message = `Действие подтверждено. Блок ${receipt.blockNumber}. Транзакция: ${receipt.hash}`;
    if (!updated) {
      showMessage(`${message}. Не удалось обновить данные.`, 'warning');
    } else {
      showMessage(message, 'success');
    }
    return receipt;
  } catch (error) {
    if (error.receipt && error.receipt.status === 0) {
      showMessage('Транзакция отклонена сетью.', 'danger');
    } else if (tx) {
      showMessage(`Транзакция отправлена: ${tx.hash}. Проверьте результат в MetaMask, прежде чем повторять действие.`, 'warning');
    } else {
      showError(error);
    }
    return null;
  } finally {
    busy = false;
    updateHeader();
  }
}

export async function initialize(onChange) {
  pageChanged = onChange;
  try {
    const response = await fetch('config.json');
    if (!response.ok) throw new InputError('Контракт не развёрнут. Сначала запустите deploy.js.');
    config = await response.json();
    if (!window.ethereum) {
      wallet.provider = new window.ethers.JsonRpcProvider(config.rpc);
    }

    document.getElementById('connect').addEventListener('click', requestAccount);
    const refreshButton = document.getElementById('refresh');
    if (refreshButton) {
      refreshButton.addEventListener('click', refreshWallet);
    }
    document.getElementById('withdraw').addEventListener('click', function () {
      transact(function (app) {
        return app.withdraw();
      });
    });
    if (window.ethereum) {
      window.ethereum.on('accountsChanged', refreshWallet);
      window.ethereum.on('chainChanged', refreshWallet);
    }
    await connectWallet();
  } catch (error) {
    clearWallet();
    showError(error);
  }
}
