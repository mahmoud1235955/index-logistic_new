# Production authentication email configuration

Status is inactive on deployed environments. The local candidate leaves production challenge email off by default. Functional staging continues to use private Mailpit.

Use this configuration only in a separately approved production relay rehearsal:

```dotenv
M6_PRODUCTION_AUTH_EMAIL=1
M6_MAIL_ENDPOINT=https://REPLACE_WITH_APPROVED_RELAY_AUTH_MESSAGE_ENDPOINT
M6_MAIL_FROM=REPLACE_WITH_VERIFIED_SENDER_ADDRESS
M6_MAIL_TOKEN_FILE=/run/secrets/auth_mail_relay_token
```

The PostgreSQL outbox worker sends a server-side HTTPS POST with a bearer token read from the mounted file and a JSON body with from, to, subject, and text. It sends a stable Idempotency-Key and rejects redirects. The generic relay must return a nonempty messageId. The direct https://api.resend.com/emails option expects id and sends recipients as an array. Apply the AuthEmailJob migration before enabling the worker. The relay endpoint must not include embedded credentials, a query string, or a fragment. A generic SMTP endpoint cannot serve this HTTP contract. Keep the token outside source control, mount it read-only for the API identity, and exclude token, challenge, address, and body fields from logs.

Before activation, verify and approve the sender and relay, confirm domain authentication and sender alignment, and test registration, password reset, expiry, one-time use, timeout behavior, and deliverability to controlled inboxes. Review anti-abuse controls, routing and monitoring, private key and token custody, handling of bounces, and rollback. Keep the application production gate closed until the owner approves activation.

For the approved production rehearsal, pass the four variables into the API service environment. Mount the relay token as a Compose secret with target auth_mail_relay_token, using an owner-managed file outside the repository. Set M6_PRODUCTION_AUTH_EMAIL to 0 to disable new production challenges. The release candidate requires a fresh build before these settings can take effect. Confirm proxy-aware rate limiting and repeat the known-versus-unknown timing rehearsal over real HTTPS before GO.

Add this API-only override to the approved release Compose invocation. The deployment environment supplies the sender, endpoint and external secret path. Set the activation flag to 1 only for the authorized relay rehearsal or release.

```yaml
services:
  api:
    environment:
      M6_PRODUCTION_AUTH_EMAIL: "${M6_PRODUCTION_AUTH_EMAIL:-0}"
      M6_MAIL_ENDPOINT: "${M6_MAIL_ENDPOINT:?Set the approved HTTPS relay}"
      M6_MAIL_FROM: "${M6_MAIL_FROM:?Set the verified sender}"
      M6_MAIL_TOKEN_FILE: /run/secrets/auth_mail_relay_token
      INDEX_TRUSTED_PROXY_IP: "${INDEX_TRUSTED_PROXY_IP:-}"
    secrets:
      - source: auth_mail_relay_token
        target: auth_mail_relay_token
secrets:
  auth_mail_relay_token:
    file: "${M6_MAIL_TOKEN_HOST_FILE:?Point to the protected relay-token file}"
```