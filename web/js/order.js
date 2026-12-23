import { wallet, config, initialize, transact, permissions, states, date, money, deadline, safeUrl, showMessage, showError } from './utils.js';

const id = Number(new URLSearchParams(window.location.search).get('id'));
const validId = Number.isSafeInteger(id) && id > 0;
const details = document.getElementById('order-details');
const takeButton = document.getElementById('take-button');
const cancelButton = document.getElementById('cancel-button');
const acceptButton = document.getElementById('accept-button');
const claimButton = document.getElementById('claim-button');
const submitForm = document.getElementById('submit-form');
const revisionForm = document.getElementById('revision-form');
const responseActions = document.getElementById('response-actions');
const rejectForm = document.getElementById('reject-form');
const disputeForm = document.getElementById('dispute-form');
const statementForm = document.getElementById('statement-form');
const decisionForm = document.getElementById('decision-form');
let order;

const eventLabels = {
  OrderCreated: 'Создан и оплачен', OrderTaken: 'Назначен исполнитель',
  OrderCancelled: 'Заказ отменён', ResultSubmitted: 'Сдан результат',
  WorkAccepted: 'Работа принята', PaymentClaimed: 'Оплата начислена',
  RevisionRequested: 'Запрошена доработка', RevisionAccepted: 'Замечания приняты',
  RevisionRejected: 'Зафиксирован отказ', DisputeOpened: 'Открыт спор',
  StatementAdded: 'Добавлено пояснение', DisputeResolved: 'Спор разрешён'
};

async function loadOrder() {
  details.hidden = true;
  if (!validId) {
    showMessage('Неверный номер заказа.', 'danger');
    return;
  }
  const contract = wallet.app;
  if (!contract) return;
  try {
    const provider = wallet.provider;
    const loaded = await contract.getOrder(id);
    const submissions = await contract.getSubmissions(id);
    const revisions = await contract.getRevisions(id);
    const dispute = await contract.getDispute(id);
    const statements = await contract.getStatements(id);
    const logs = await provider.getLogs({ address: contract.target, fromBlock: config.blockNumber });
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
    const revisionList = document.getElementById('revisions');
    const revisionTemplate = document.getElementById('revision-template');
    revisionList.replaceChildren();
    for (const item of revisions) {
      let answer = 'Ожидает ответа';
      if (Number(item.responseAt) > 0) {
        answer = `Отказ: ${item.refusalReason}`;
        if (item.accepted) answer = `Доработка до ${date(item.revisionEnd)}`;
      }
      const row = revisionTemplate.content.cloneNode(true);
      row.querySelector('.revision-version').textContent = `К версии ${item.submissionVersion}, ответ до ${date(item.responseEnd)}`;
      row.querySelector('.revision-issues').textContent = item.issues;
      row.querySelector('.revision-answer').textContent = answer;
      revisionList.append(row);
    }
    document.getElementById('revisions-section').hidden = revisions.length === 0;
    document.getElementById('dispute-section').hidden = Number(dispute.openedAt) === 0;
    document.getElementById('dispute-opener').textContent = dispute.opener;
    document.getElementById('dispute-reason-text').textContent = dispute.reason;
    const statementList = document.getElementById('statements');
    const statementTemplate = document.getElementById('statement-template');
    statementList.replaceChildren();
    for (const item of statements) {
      const row = statementTemplate.content.cloneNode(true);
      row.querySelector('.statement-author').textContent = `${item.author}, ${date(item.createdAt)}`;
      row.querySelector('.statement-text').textContent = item.text;
      statementList.append(row);
    }
    document.getElementById('decision-section').hidden = Number(dispute.resolvedAt) === 0;
    document.getElementById('decision-text').textContent = dispute.decision;
    document.getElementById('decision-amounts').textContent = `Исполнителю: ${money(dispute.freelancerAmount)}. Заказчику: ${money(order.amount - dispute.freelancerAmount)}.`;
    const history = document.getElementById('history');
    history.replaceChildren();
    for (const log of logs) {
      let parsed;
      try {
        parsed = contract.interface.parseLog(log);
      } catch {
        continue;
      }
      if (!parsed) continue;
      const label = eventLabels[parsed.name];
      if (!label || Number(parsed.args.orderId) !== id) continue;
      const row = document.createElement('li');
      row.textContent = `${label}, блок ${log.blockNumber}`;
      history.append(row);
    }
    const rights = permissions(order);
    takeButton.hidden = !rights.take;
    cancelButton.hidden = !rights.cancel;
    acceptButton.hidden = !rights.accept;
    claimButton.hidden = !rights.claim;
    submitForm.hidden = !rights.submit;
    revisionForm.hidden = !rights.request;
    responseActions.hidden = !rights.respond;
    disputeForm.hidden = !rights.dispute;
    statementForm.hidden = !rights.statement;
    decisionForm.hidden = !rights.resolve;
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
document.getElementById('accept-revision-button').addEventListener('click', function () {
  transact(function (app) {
    return app.acceptRevision(id);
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
revisionForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  const issues = document.getElementById('revision-issues').value.trim();
  const receipt = await transact(function (app) {
    return app.requestRevision(id, issues);
  });
  if (receipt) revisionForm.reset();
});
rejectForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  const reason = document.getElementById('refusal-reason').value.trim();
  const receipt = await transact(function (app) {
    return app.rejectRevision(id, reason);
  });
  if (receipt) rejectForm.reset();
});
disputeForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  const reason = document.getElementById('dispute-reason').value.trim();
  const receipt = await transact(function (app) {
    return app.openDispute(id, reason);
  });
  if (receipt) disputeForm.reset();
});
statementForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  const text = document.getElementById('statement-text').value.trim();
  const receipt = await transact(function (app) {
    return app.addStatement(id, text);
  });
  if (receipt) statementForm.reset();
});
decisionForm.addEventListener('submit', async function (event) {
  event.preventDefault();
  try {
    const amount = window.ethers.parseEther(document.getElementById('freelancer-amount').value);
    const decision = document.getElementById('decision').value.trim();
    const receipt = await transact(function (app) {
      return app.resolveDispute(id, amount, decision);
    });
    if (receipt) decisionForm.reset();
  } catch (error) {
    showError(error);
  }
});
document.getElementById('freelancer-amount').addEventListener('input', function (event) {
  try {
    const amount = window.ethers.parseEther(event.target.value);
    if (amount < 0n || amount > order.amount) {
      document.getElementById('client-remainder').textContent = `Введите сумму от 0 до ${money(order.amount)}`;
    } else {
      document.getElementById('client-remainder').textContent = `Заказчику: ${money(order.amount - amount)}`;
    }
  } catch {
    document.getElementById('client-remainder').textContent = 'Введите сумму исполнителю';
  }
});

initialize(loadOrder);
