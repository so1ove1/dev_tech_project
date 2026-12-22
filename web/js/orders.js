import { wallet, State, initialize, states, money, deadline } from './utils.js';

const list = document.getElementById('orders');
const template = document.getElementById('order-template');
let filter = 'all';
if (new URLSearchParams(window.location.search).get('filter') === 'disputed') {
  filter = 'disputed';
}
let lastAccount;
let orders = [];

function matches(order) {
  if (filter === 'open') return Number(order.state) === State.Open;
  if (filter === 'disputed') return Number(order.state) === State.Disputed;
  if (filter === 'mine') {
    const account = wallet.account.toLowerCase();
    return order.client.toLowerCase() === account || order.freelancer.toLowerCase() === account;
  }
  return true;
}

function renderFilters() {
  document.getElementById('filter-all').classList.toggle('active', filter === 'all');
  document.getElementById('filter-open').classList.toggle('active', filter === 'open');
  document.getElementById('filter-mine').classList.toggle('active', filter === 'mine');
  document.getElementById('filter-disputed').classList.toggle('active', filter === 'disputed');
}

function render() {
  const visible = orders.filter(matches);
  renderFilters();
  list.replaceChildren();
  for (const order of visible) {
    const card = template.content.cloneNode(true);
    card.querySelector('.order-title').textContent = `Заказ №${order.id}`;
    card.querySelector('.order-state').textContent = states[Number(order.state)];
    card.querySelector('.order-description').textContent = order.description;
    card.querySelector('.order-amount').textContent = money(order.amount);
    card.querySelector('.order-deadline').textContent = deadline(order);
    card.querySelector('.order-link').href = `order.html?id=${order.id}`;
    list.append(card);
  }
  document.getElementById('empty').hidden = visible.length > 0;
}

async function loadOrders() {
  const contract = wallet.app;
  if (!contract) {
    orders = [];
    render();
    return;
  }
  const loaded = [];
  const count = Number(await contract.orderCount());
  for (let id = count; id >= 1; id--) {
    const order = await contract.getOrder(id);
    loaded.push({
      id: id,
      description: order.description,
      amount: order.amount,
      state: order.state,
      client: order.client,
      freelancer: order.freelancer,
      workEnd: order.workEnd,
      reviewEnd: order.reviewEnd,
      responseEnd: order.responseEnd,
      revisionEnd: order.revisionEnd
    });
  }
  const account = wallet.account.toLowerCase();
  if (lastAccount !== undefined && account !== lastAccount) {
    filter = 'all';
  }
  if (account !== lastAccount && account === wallet.support.toLowerCase()) {
    filter = 'disputed';
  }
  lastAccount = account;
  orders = loaded;
  render();
}

for (const name of ['all', 'open', 'mine', 'disputed']) {
  document.getElementById(`filter-${name}`).addEventListener('click', function () {
    filter = name;
    render();
  });
}

renderFilters();
initialize(loadOrders);
