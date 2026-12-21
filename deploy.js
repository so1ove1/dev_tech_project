import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';

const rpc = 'http://127.0.0.1:8545';
const from = '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266';
const support = from;
const chainId = Number(execFileSync('cast', ['chain-id', '--rpc-url', rpc], { encoding: 'utf8' }));
if (chainId !== 31337) throw new Error('Для развёртывания нужна локальная сеть Anvil 31337');

const deployed = JSON.parse(execFileSync('forge', [
  'create', 'src/FreelanceEscrow.sol:FreelanceEscrow',
  '--rpc-url', rpc, '--from', from, '--unlocked', '--broadcast', '--json',
  '--constructor-args', support
], { encoding: 'utf8' }));
const receipt = JSON.parse(execFileSync('cast', [
  'receipt', deployed.transactionHash, '--rpc-url', rpc, '--json'
], { encoding: 'utf8' }));
const artifact = JSON.parse(await readFile('out/FreelanceEscrow.sol/FreelanceEscrow.json', 'utf8'));
const config = {
  rpc: rpc,
  chainId: chainId,
  address: deployed.deployedTo,
  support: support,
  blockNumber: Number(receipt.blockNumber),
  abi: artifact.abi
};
await writeFile('web/config.json', JSON.stringify(config, null, 2));
console.log(`Контракт: ${config.address}`);
console.log(`Поддержка: ${support}`);
