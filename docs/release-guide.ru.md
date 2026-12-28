# FoodMatch. От локального API до TestFlight

В примере Express работает на Render в регионе Frankfurt, статические страницы остаются на united-domains. Выбор Render можно заменить любым хостингом Node.js с постоянным процессом и HTTPS. Инструкция не создаёт платные ресурсы и не меняет DNS.

## 1. Выбери версию и окружение

1. Собери изменения в одной ветке релиза. Если PR зависят друг от друга, сначала объедини базовый PR и проверь целевую ветку следующего. Запиши SHA проверенного коммита.
2. Запусти [проверки](../README.md#checks). Убедись, что в GitHub Actions успешно завершились обе проверки безопасности именно для выбранного коммита.
3. Для первого прогона используй тестовый Supabase и отдельный набор тестовых аккаунтов. Для публикации подготовь отдельный проект, учётные записи, почту и Cloudinary. Включи MFA для администраторов, проверь права участников и возможность восстановления резервной копии. Не копируй тестовых пользователей в production.

## 2. Подготовь Supabase

В целевом проекте открой Connect и настройки API Keys. Сохрани в менеджере секретов URL проекта, публичный ключ, серверный ключ и строку подключения PostgreSQL. Для постоянного сервиса выбери Direct, если хост поддерживает IPv6, либо Session pooler для IPv4. Пароль базы в URI должен быть закодирован. Настрой проверку TLS с корневым сертификатом из Supabase. Не отключай проверку сертификатов.

Из корня репозитория после установки пакетов API выполни команды по одной. Вместо PROJECT_REF укажи идентификатор целевого проекта. До последней команды сверь проект, резервную копию и весь список операций.

```sh
cd backend
npm ci
npx supabase login
npx supabase link --project-ref PROJECT_REF --workdir ..
npx supabase migration list --workdir ..
npx supabase db push --dry-run --workdir ..
```

В проверенном проекте разработки уже есть 20 версий до 20261218183924 включительно. Версии 20261206000100 и 20261210000100 восстановлены в Git из исходных веток и совпадают с SQL в базе. Повторно вручную их не выполняй. В таком проекте ожидается только новая миграция 20261223210000. Она ограничивает вызов функции создания профиля и очищает записи Final Swipe при удалении профиля. При несовпадении истории сначала сверь SQL. Не помечай отсутствующие изменения как применённые.

После проверки выполни `npx supabase db push --workdir ..`. Проверку сначала проведи на тестовом проекте. Не выполняй db reset на рабочем проекте.

**Каталог переносится отдельно.** В seed.sql нет рецептов. Подготовь административный экспорт только проверенных общедоступных блюд без владельца и их зависимостей. Нужны ingredients, dishes с content_translations, dish_sections, dish_components, dish_component_measurements, dish_tags и dish_instructions. Сохрани UUID и порядок шагов. Не переноси auth, профили, приватные рецепты, фотографии пользователей и покупки. Сначала проверь импорт в пустой тестовой базе. Если у рабочих фото меняется облако, перенеси их и обнови URL до проверки.

В SQL Editor выполни [проверку каталога](../supabase/checks/catalog_readiness.sql). Для текущего снимка ожидаются 239 уникальных названий, 1293 шага и нули во всех счётчиках ошибок. Проверка оценивает заполненность данных, содержимое фотографий и точность рецептов проверяются отдельно. На компьютере с закрытой конфигурацией целевого проекта выполни из backend `npm run supabase:schema:check` и `npm run supabase:rls:check`.

В Authentication → URL Configuration добавь точный Redirect URL `foodmatch://reset-password`. В шаблоне Reset Password оставь `{{ .ConfirmationURL }}`. Подключи Custom SMTP, проверь домен отправителя, SPF, DKIM и доставку на два разных почтовых сервиса. Согласуй Confirm email с настройкой API. Включи защиту от скомпрометированных паролей, если она доступна на тарифе. Проверь регистрацию и восстановление на том же устройстве, включая повторную и просроченную ссылку.

## 3. Разверни Express

В [Render Dashboard](https://dashboard.render.com/) выбери **New → Web Service**, подключи GitHub, выдай доступ только к FoodMatch-App. Выбери ветку с проверенными изменениями. Для начала оставь автоматическую публикацию выключенной. Для App Review нужен постоянно доступный сервер.

| Поле | Значение |
| --- | --- |
| Root Directory | backend |
| Runtime | Node |
| Build Command | npm ci --include=dev && npm run build |
| Start Command | npm start |
| Health Check Path | /api/health |
| Region | Frankfurt, если база также во Франкфурте |

В Environment добавь переменные. Секреты вводятся в панели сервиса. Файл .env на GitHub загружать не нужно.

| Ключ | Что указать |
| --- | --- |
| NODE_VERSION | 24 |
| NODE_ENV | production |
| PORT | 10000 для этого примера, сервер требует явное значение |
| HOST | 0.0.0.0 |
| DATA_STORE | supabase |
| SUPABASE_URL | HTTPS-корень проекта без /auth/v1 или /rest/v1 |
| SUPABASE_ANON_KEY | публичный ключ приложения из этого проекта |
| SUPABASE_SERVICE_ROLE_KEY | серверный ключ того же проекта, только на API |
| SUPABASE_DB_URL | строка PostgreSQL из Connect |
| CORS_ORIGINS | https://food-match.net и при необходимости другие разрешённые HTTPS-источники через запятую, без пути и конечного слэша |
| CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY, CLOUDINARY_API_SECRET | три отдельные переменные из одного окружения Cloudinary |
| REQUIRE_EMAIL_VERIFICATION | true или false в соответствии с Supabase |
| TRUST_PROXY_HOPS | 0 для прямого доступа. Для прокси выясни длину доверенной цепочки у хостинга. 1 подходит только для единственного доверенного узла на всех путях |

Не переноси локальный FRONTEND_URL и старые MongoDB-переменные. После Create Web Service дождись запуска. Открой адрес сервиса с добавлением `/api/health`. Ожидается `{"status":"ok"}`. Если сборка не проходит, проверь наличие TypeScript в build-окружении. Если процесс завершается при старте, проверь PORT, формат HTTPS-адресов, подключение к PostgreSQL, доступность IPv4 и сертификат.

Проверь, что разные устройства не делят один лимит запросов за прокси. До горизонтального масштабирования подключи общее хранилище ограничений. Настрой оповещения о недоступности и росте 5xx. Запрети сохранение тел запросов, заголовков авторизации и query string на прокси и сайте, особенно для /join/.

## 4. Привяжи api.food-match.net и страницы

1. В сервисе Render открой **Settings → Custom Domains → Add Custom Domain**, укажи `api.food-match.net`. Скопируй имя хоста вида `имя-сервиса.onrender.com`.
2. В united-domains открой **Domain-Portfolio → food-match.net → DNS → CNAME (Nur für Subdomains) → Hinzufügen**. В поле поддомена введи `api`, в Ziel / Data / Wert вставь имя хоста Render без https и пути. Проверь, что для самого api нет конфликтующей записи. Не меняй корень домена, www, MX, SPF и DKIM.
3. Вернись в Render и нажми Verify. Дождись сертификата. Открой [проверку API](https://api.food-match.net/api/health). При ERR_NAME_NOT_RESOLVED проверь DNS. Если есть HTTP-ответ, DNS уже отработал.
4. В копии [формы](../backend/public/delete-account/index.html) поставь в meta foodmatch-api-origin значение `https://api.food-match.net`. Через SFTP загрузи index.html, style.css и delete-account.js в delete-account рядом с join. Проверь с отдельным тестовым аккаунтом и неправильным паролем, затем с правильным. Рабочий тест удаляет аккаунт.
5. Подготовь [четыре страницы сайта](legal/README.md). Публикуй только согласованные тексты. Добавь ссылки на политику и Impressum на главной, на страницах приглашения и удаления. Проверь их в приватной вкладке без входа. На сайте не должно быть ключей Supabase и Cloudinary.
6. Проверь [сценарии безопасности](security/account-recovery-invites-qa.md). В закрытом окружении с SUPABASE_DB_URL, API_BASE_URL и короткоживущим QA_USER_TOKEN выполни `npm run test:production-readiness` из backend. Без токена часть проверок будет пропущена. Не сохраняй токен в репозитории и истории терминала. Ожидается 401 на анонимный запрос каталога и 200 с авторизацией. Проверь создание фото, смену аккаунта, историю партнёра и удаление изображений.

## 5. Собери мобильное приложение

Вне репозитория создай файл foodmatch.local.json. Включи PUBLIC_PAGES_ENABLED только после публикации всех страниц. В клиент передаются только публичные параметры.

```json
{
  "SUPABASE_URL": "https://PROJECT_REF.supabase.co",
  "SUPABASE_ANON_KEY": "PUBLIC_CLIENT_KEY",
  "API_BASE_URL": "https://api.food-match.net",
  "PRODUCTION_API_HOST": "api.food-match.net",
  "PUBLIC_PAGES_ENABLED": "true"
}
```

Из food_match выполни `flutter run --dart-define-from-file=/path/to/foodmatch.local.json`. Для проверки используй отдельные сборки с настройками тестового и рабочего окружений. Проверь светлую и тёмную темы, английский и немецкий языки, увеличенный шрифт, узкий экран, отсутствие сети, повторные нажатия и восстановление после перезапуска.

## 6. Что требует отдельной интеграции

- **Premium.** Текущий адаптер не принимает деньги. До публичной подачи либо полностью исключи точки продажи, цены и обещание пробного периода из сборки, либо подключи StoreKit, товары App Store Connect, серверную проверку, восстановление, отмену и уведомления. Проверь Sandbox на двух аккаунтах, включая возврат и истечение подписки. [Технический план](premium-store-integration.md).
- **Final Swipe.** Наличие таблиц в базе не активирует платный доступ или рекламу. Отдельно согласуй перенос кода из ветки feat/final-swipe-entitlements и тесты прав. Не включай рекламу без проверки согласия, SDK и правил магазинов.
- **Вход и профиль.** Доступен вход по почте. Кнопки Apple и Google скрыты до подключения OAuth. Имя и почта отображаются только для чтения. Автоэкспорт, push, рейтинг и публикация ссылки на магазин пока отсутствуют. Для запросов данных нужен действующий канал поддержки.
- **Лицензии и данные.** Подтверди права на изображения, тексты рецептов, шрифты и анимации. Проверь сетевую загрузку шрифтов и CDN в релизной сборке. Подготовь процесс обработки жалоб на пользовательский контент и запросов на удаление. Перед открытием GitHub проверь отдельно историю, PR, Actions и артефакты. Смена видимости и выдача лицензии требуют решения владельца.

## 7. TestFlight и App Review

1. В Apple Developer зарегистрируй уникальный Bundle ID, например net.foodmatch.app, если он доступен. Текущее значение com.example.foodMatch тестовое. В Xcode открой ios/Runner.xcworkspace, выбери Runner → Signing & Capabilities, свою Team и одинаковый ID для всех конфигураций. Согласуй расширения и тестовые цели. Проверь URL scheme foodmatch и тексты разрешений камеры и фото. Для Android отдельно замени com.example и отладочную подпись.
2. В App Store Connect открой My Apps → «+» → New App. Выбери iOS, язык, название, зарегистрированный Bundle ID и собственный уникальный SKU. Проверь договоры и статус продавца для ЕС.
3. На Mac с поддерживаемыми Xcode и iOS SDK либо на подписанном macOS CI из food_match выполни следующие команды. Встроенный codemagic.yaml собирает только симулятор.

```sh
flutter pub get
flutter analyze
flutter test
flutter build ipa --release --build-name=1.0.0 --build-number=1 --dart-define-from-file=/path/to/foodmatch.local.json
```

4. Проверь архив в Xcode Organizer, затем Distribute App → App Store Connect → Upload либо загрузи IPA через Transporter. Каждая повторная загрузка требует нового build number. Проверь предупреждения о подписи, privacy manifests, причинах использования API и экспортном контроле.
5. В TestFlight выбери обработанную сборку, добавь внутренних тестировщиков и повтори двухпользовательские сценарии. Для внешней группы подготовь сведения для Beta App Review. До публичной подачи проверь приложение на физических устройствах.
6. Заполни описание, скриншоты, возрастную категорию, App Privacy по фактическим данным приложения и SDK, Support URL, Privacy Policy URL и сведения для проверки. Предоставь проверяющим рабочий тестовый доступ к обоим участникам и шаги для генерации свежего кода. Не отправляй пароли через Git. Убедись, что сервер доступен и в приложении нет временных страниц.
7. При проблеме останови распространение, верни проверенную сборку API и повтори smoke-тест. Откат приложения не отменяет миграции. Перед восстановлением базы оцени новые записи пользователей, сначала восстанови копию в отдельный проект и проверь целостность.

## Справка

[Render](https://render.com/docs/deploy-node-express-app) · [DNS](https://render.com/docs/configure-other-dns) · [united-domains](https://www.united-domains.de/help/faq-article/wie-kann-ich-einen-cname-eintrag-fuer-eine-einzelne-subdomain-hinterlegen/) · [Express](https://expressjs.com/en/guide/behind-proxies/) · [Supabase](https://supabase.com/docs/guides/deployment/going-into-prod) · [Flutter iOS](https://docs.flutter.dev/deployment/ios) · [Требования Apple](https://developer.apple.com/support/upcoming-requirements/) · [App Review](https://developer.apple.com/app-store/review/guidelines/) · [Статус продавца в ЕС](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/)
