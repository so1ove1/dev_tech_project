import { wallet, config, initialize, transact, permissions, states, date, money, deadline, safeUrl, showMessage, showError } from './utils.js';

const id = Number(new URLSearchParams(window.location.search).get('id'));
const validId = Number.isSafeInteger(id) && id > 0;
const details = document.getElementById('order-details');
const takeButton = document.getElementById('take-button');
const cancelButton = document.getElementById('cancel-button');
const acceptButton = document.getElementById('accept-button');
const claimButton = document.getElementById('claim-button');
const submitForm = document.getElementById('submit-form');
let order;

async function loadOrder() {
  details.hidden = true;
  if (!validId) {
    showMessage('Неверный номер заказа.', 'danger');
    return;
  }
  const contract = wallet.app;
  if (!contract) return;
  try {
    const loaded = await contract.getOrder(id);
    const submissions = await contract.getSubmissions(id);
    order = loaded;
    document.getElementById('order-title').textContent = `Заказ №${id}`;
    document.getElementById('order-state').textContent = states[Number(order.state)];
    document.getElementById('order-amount').textContent = money(order.amount);
    document.getElementById('order-reserve').textContent = `В резерве: ${money(order.reserve)}`;
    document.getElementById('order-deadline').textContent = deadline(order);
    document.getElementById('order-description').textContent = order.description;
    document.getElementById('order-expected').textContent = order.expectedResult;
    document.getElementById('order-client').textContent = order.client;
    document.getElementById('order-worker').textContent = 'Не назначен';
    if (order.freelancer !== window.ethers.ZeroAddress) document.getElementById('order-worker').textContent = order.freelancer;
    document.getElementById('order-work-end').textContent = date(order.workEnd);

    const versions = document.getElementById('versions');
    const versionTemplate = document.getElementById('version-template');
    versions.replaceChildren();
    for (let index = 0; index < submissions.length; index++) {
      const item = submissions[index];
      const row = versionTemplate.content.cloneNode(true);
      row.querySelector('.version-label').textContent = `Версия ${index + 1}: `;
      const result = row.querySelector('.version-result');
      result.textContent = item.resultUrl;
      const url = safeUrl(item.resultUrl);
      if (url) {
        const link = document.createElement('a');
        link.href = url;
        link.textContent = item.resultUrl;
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
        result.replaceChildren(link);
      }
      row.querySelector('.version-date').textContent = date(item.submittedAt);
      versions.append(row);
    }
    document.getElementById('versions-section').hidden = submissions.length === 0;
    const rights = permissions(order);
    takeButton.hidden = !rights.take;
    cancelButton.hidden = !rights.cancel;
    acceptButton.hidden = !rights.accept;
    claimButton.hidden = !rights.claim;
    submitForm.hidden = !rights.submit;
    document.getElementById('no-actions').hidden = Object.values(rights).includes(true);
    details.hidden = false;
  } catch (error) {
    showError(error);
  }
}

takeButton.addEventListener('click', function () {
  transact(function (app) {
    return app.takeOrder(id);
  });
});
cancelButton.addEventListener('click', function () {
  transact(function (app) {
    return app.cancelOrder(id);
  });
});
acceptButton.addEventListener('click', function () {
  transact(function (app) {
    return app.acceptWork(id);
  });
});
claimButton.addEventListener('click', function () {
  transact(function (app) {
    return app.claimPayment(id);
  });
});

submitForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  const url = document.getElementById('result-url').value.trim();
  const receipt = await transact(function (app) {
    return app.submitResult(id, url);
  });
  if (receipt) submitForm.reset();
});

initialize(loadOrder);