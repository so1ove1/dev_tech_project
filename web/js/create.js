import { wallet, initialize, transact, showError, showMessage, InputError } from './utils.js';

const form = document.getElementById('create-form');
const fields = document.getElementById('create-fields');

function updateForm() {
  fields.disabled = !wallet.app || !wallet.account;
  if (wallet.account && wallet.account.toLowerCase() === wallet.support.toLowerCase()) {
    fields.disabled = true;
    showMessage('Поддержка не создаёт заказы.', 'warning');
  }
}

form.addEventListener('submit', async function (event) {
  event.preventDefault();
  try {
    const amount = window.ethers.parseEther(document.getElementById('amount').value);
    const end = Math.floor(new Date(document.getElementById('work-end').value).getTime() / 1000);
    if (amount <= 0n) throw new InputError('Вознаграждение должно быть больше нуля.');
    if (!Number.isInteger(end) || end <= wallet.now) throw new InputError('Укажите будущий срок выполнения.');
    const description = document.getElementById('description').value.trim();
    const expected = document.getElementById('expected').value.trim();
    const contract = wallet.app;
    const receipt = await transact(function (app) {
      return app.createOrder(description, expected, end, { value: amount });
    });
    if (!receipt) return;
    for (const log of receipt.logs) {
      if (log.address.toLowerCase() !== contract.target.toLowerCase()) continue;
      const parsed = contract.interface.parseLog(log);
      if (!parsed) continue;
      if (parsed.name === 'OrderCreated') {
        window.location.href = `order.html?id=${parsed.args.orderId.toString()}`;
        return;
      }
    }
    showMessage(`Заказ создан. Транзакция: ${receipt.hash}. Откройте список заказов.`, 'success');
  } catch (error) {
    showError(error);
  }
});

initialize(updateForm);
