# Сервис для фрилансеров с оплатой через смарт-контракты

Авторы проекта:

- Соловьёв Даниил Дмитриевич (so1ove1)
- Буздыган Мария Викторовна (Kid-1504)
- Басманов Семён Сергеевич (nicotinovi)

Группа: 2462-ДБ

## Описание проекта

Заказчик публикует задание и сразу вносит оплату в ETH. Смарт-контракт резервирует эту сумму. Исполнитель отправляет ссылку на готовую работу, а заказчик проверяет результат. Если стороны не договорились, спор решает поддержка.

## Используемые технологии

- Смарт-контракт написан на Solidity 0.8.28.
- Forge собирает его и запускает тесты.
- Anvil создаёт локальную сеть Ethereum.
- Для сайта используются HTML, CSS, JavaScript и Bootstrap 5.3.3.
- Сайт вызывает функции контракта через ethers.js 6.13.4.
- Пользователь подтверждает транзакции в MetaMask.

## Бизнес-логика

| Статус заказа | Пояснение |
| --- | --- |
| Открыт | Заказчик указывает задание, ожидаемый результат, срок и сумму. Пока заказ свободен, заказчик может его отменить |
| В работе | Исполнитель берёт заказ и отправляет ссылку на результат. Свой заказ взять нельзя |
| На проверке | У заказчика есть 72 часа на проверку каждой версии. Он может принять работу, запросить доработку или открыть спор |
| Ожидает ответа | У исполнителя есть 24 часа на ответ. Он может согласиться или объяснить отказ. При отказе открывается спор |
| На доработке | После согласия у исполнителя есть 72 часа на исправления. При повторной сдаче срок проверки начинается заново |
| Спор | Стороны дают пояснения. Деньги остаются в контракте до решения поддержки |
| Завершён | Контракт начислил исполнителю всю сумму заказа |
| Отменён | Заказчик может вывести всю сумму заказа |
| Спор разрешён | Поддержка определяет долю исполнителя. Контракт начисляет остаток заказчику |

Заказчик может принять работу в статусах "На проверке", "Ожидает ответа" и "На доработке". В этом случае контракт сразу начисляет исполнителю всю сумму.

Заказчик и исполнитель могут открыть спор во время работы, проверки, ожидания ответа или доработки. Поддержка решает споры. Создавать и брать заказы она не может.

При создании заказа контракт проверяет, что срок выполнения ещё не истёк. Если срок выполнения, ответа на замечания или доработки прошёл, статус заказа сам не меняется. Исполнитель всё ещё может сдать работу, ответить на замечания или прислать исправления, пока заказчик не принял работу и никто не открыл спор.

Если через 72 часа после сдачи заказ всё ещё на проверке, оставить замечания или открыть спор уже нельзя. Исполнитель может нажать "Зачислить к выводу" и подтвердить транзакцию. Контракт завершит заказ и начислит вознаграждение.

Чтобы получить деньги на кошелёк, нужно нажать "Вывести" и подтвердить отдельную транзакцию. Контракт переведёт всю сумму, начисленную этому адресу по всем заказам.

## Архитектура приложения

```mermaid
flowchart TD
    Deploy["deploy.js"] -->|Создаёт| Config["web/config.json"]
    Config -->|Адрес и ABI контракта| JS["JavaScript и ethers.js"]
    Site["Страницы сайта"] --> JS
    JS -->|Чтение и запрос подписи| Wallet["MetaMask"]
    Wallet -->|Запросы и транзакции| Network["Anvil"]
    JS -->|Чтение без установленного MetaMask| Network
    Deploy -->|Развёртывает контракт| Network
    Network --> Contract["FreelanceEscrow"]
```

Скрипт `deploy.js` развёртывает контракт в сети Anvil и создаёт `web/config.json`. Из этого файла сайт берёт адрес контракта и его интерфейс (ABI).

Если в браузере установлен MetaMask, сайт читает данные и отправляет транзакции через него. Без MetaMask сайт обращается напрямую к Anvil. В этом случае заказы можно только просматривать.

| Страница | Скрипт | Назначение |
| --- | --- | --- |
| `web/index.html` | `web/js/orders.js` | Список заказов и фильтры |
| `web/create.html` | `web/js/create.js` | Создание заказа и внесение оплаты |
| `web/order.html` | `web/js/order.js` | Карточка заказа, сдача и приёмка работы, доработки и споры |

Все три страницы используют `web/js/utils.js`. В нём собраны функции для подключения кошелька, отправки транзакций и проверки доступных действий.

## Структура смарт-контракта

Контракт `FreelanceEscrow` находится в `src/FreelanceEscrow.sol`. В `support` записан адрес поддержки. В пяти хранилищах `mapping` ключом служит номер заказа. По нему контракт находит условия заказа, версии работы, замечания, спор и пояснения сторон. В `credits` контракт хранит сумму к выводу по адресу кошелька.

Поле `submissionVersion` указывает, к какой версии работы относятся замечания. В `State` перечислены статусы заказа в том же порядке, что и в таблице выше.

```mermaid
classDiagram
    direction LR
    class FreelanceEscrow {
        +address support
        +uint256 orderCount
        +uint256 REVIEW_PERIOD
        +uint256 RESPONSE_PERIOD
        +uint256 REVISION_PERIOD
        +mapping credits
        -mapping orders
        -mapping submissions
        -mapping revisions
        -mapping disputes
        -mapping statements
        -bool entered
        +constructor(supportAddress)
        +createOrder(description, expectedResult, workEnd)
        +takeOrder(id)
        +cancelOrder(id)
        +submitResult(id, resultUrl)
        +acceptWork(id)
        +claimPayment(id)
        +requestRevision(id, issues)
        +acceptRevision(id)
        +rejectRevision(id, reason)
        +openDispute(id, reason)
        +addStatement(id, text)
        +resolveDispute(id, freelancerAmount, decision)
        +withdraw()
        +getOrder(id)
        +getSubmissions(id)
        +getRevisions(id)
        +getDispute(id)
        +getStatements(id)
        +canClaim(id)
        -findOrder(id)
        -startDispute(id, order, reason)
        -settle(order, state, freelancerAmount)
    }
    class State {
        <<enumeration>>
        Open
        Working
        Review
        AwaitingResponse
        Revising
        Disputed
        Completed
        Cancelled
        Resolved
    }
    class Order {
        address client
        address freelancer
        uint256 amount
        uint256 reserve
        State state
        string description
        string expectedResult
        uint256 workEnd
        uint256 createdAt
        uint256 reviewEnd
        uint256 responseEnd
        uint256 revisionEnd
    }
    class Submission {
        string resultUrl
        uint256 submittedAt
    }
    class Revision {
        uint256 submissionVersion
        string issues
        uint256 requestedAt
        uint256 responseEnd
        uint256 responseAt
        bool accepted
        string refusalReason
        uint256 revisionEnd
    }
    class Dispute {
        address opener
        string reason
        uint256 openedAt
        uint256 resolvedAt
        uint256 freelancerAmount
        string decision
    }
    class Statement {
        address author
        string text
        uint256 createdAt
    }
    FreelanceEscrow "1" --> "0..*" Order : заказы
    Order --> State : статус
    Order "1" --> "0..*" Submission : версии
    Order "1" --> "0..*" Revision : замечания
    Order "1" --> "0..1" Dispute : спор
    Dispute "1" --> "0..*" Statement : пояснения
```

## Сборка и запуск

Для запуска понадобятся Git, Foundry v1.10.1 и Node.js с npm. Для работы с заказами установите расширение MetaMask. Для тестов используется forge-std v1.9.7.

### Подготовка при первом запуске

Откройте PowerShell в папке, куда хотите скачать проект.

```
git clone https://github.com/so1ove1/dev_tech_project.git
cd dev_tech_project
```

Все следующие команды выполняйте из корня проекта.

Создайте папку `web/lib` и сохраните в неё три файла.

- https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css
- https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/js/bootstrap.bundle.min.js
- https://cdn.jsdelivr.net/npm/ethers@6.13.4/dist/ethers.umd.min.js

Установите библиотеку для тестов.

```
forge install --no-git --shallow foundry-rs/forge-std@v1.9.7
```

### Запуск сети и сайта

В первом окне PowerShell соберите проект и запустите Anvil.

```
forge build
anvil
```

Откройте второе окно PowerShell в корне проекта. Разверните контракт и запустите сайт.

```
node deploy.js
npx http-server web
```

Оставьте оба окна открытыми. Адрес сайта показывается в терминале после выполнения последней команды, обычно это http://127.0.0.1:8080.

После перезапуска Anvil снова выполните `node deploy.js` и обновите страницу.

### Настройка MetaMask

1. Добавьте сеть Anvil с URL-адресом RPC `http://127.0.0.1:8545`, ID блокчейна `31337` и символом валюты `ETH`.
2. Импортируйте три аккаунта по приватным ключам из окна Anvil. У аккаунта №0 права поддержки. Для заказчика выберите №1, для исполнителя №2. Их можно поменять местами.
3. На сайте нажмите "Подключить MetaMask".

## Тестирование

Выполните команды из корня проекта. Для запуска тестов Anvil не нужен.

```
forge test
forge coverage --exclude-tests
```

Первая команда запускает тесты контракта. Вторая показывает покрытие без тестовых файлов. Процент покрытых строк указан в столбце Lines.
