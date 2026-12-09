# L01 Leopard and Zoho integration decision

## Confirmed owner decisions

Index Logistics is the public customer application. The separate Leopard website handles marketing and acquisition. Zoho is intended for internal management, n8n for automation, NestJS/PostgreSQL for the independent application, and Contabo for infrastructure. Keep internal records, agent management, rates, margins, costs, and notes out of the public application. A separate Leopard desktop application is outside scope.

Implement provider-independent contracts and mock adapters. PostgreSQL remains authoritative while live integration is disabled. Keep core workflows independent of Zoho. Do not enable subscriptions, OAuth credentials, external notifications, real data transfer or production deployment as part of L01.

## Provisional synchronization contracts

| Direction | Target | Allowlisted data |
| --- | --- | --- |
| Index Logistics to Zoho | CRM customers | Customer reference, authorized customer and company names, consented email and telephone, country and acquisition source. |
| Index Logistics to Zoho | CRM RFQs | RFQ and customer references, mode, origin, destination, commodity, weight, volume, dimensions, Incoterm, ready date and status. |
| Zoho to Index Logistics | CRM-approved quotation projection | RFQ and quotation references, approved price, currency, validity, approved terms and status. |
| Zoho to Index Logistics | Creator shipment projection | Shipment and RFQ references, mode, customer-visible tracking number, estimated departure and arrival, approved milestones and status. |
| Both directions | Desk support | Ticket and customer references, subject, authorized message, ticket status and approved response. |

Index Logistics remains authoritative for accounts, authentication, privacy, consent, M7, original RFQs and public records. After live validation, CRM owns internal sales and approved commercial quotations, Creator owns internal shipments and approved milestones, and Desk owns internal ticket management. Books or Invoice owns accounting and invoices subject to Egyptian compliance validation. PostgreSQL stores the authorized customer projections and the event and document audit records.

Other intended applications are WorkDrive for internal documents, Mail for business communication, Social and Campaigns for marketing, Analytics for management reporting, and Flow or n8n for automation. Creator may separately manage agents and suppliers internally. These are integration candidates. Account-specific tools, free-tier entitlements, API availability, scopes and regional data handling remain unverified. There are no live OAuth, webhook or paid API clients in L01. Before activation, validate the account and required scopes, establish encrypted credential storage, approve transfer/retention consent, verify webhook authentication and monotonic sequencing, test retry/reconciliation against sandbox fixtures, and obtain owner approval.

## Local implementation

Local staff-published updates and scanned PDFs are accessible only to the consenting member of the owning organization. Existing freight tracking remains available under its prior authorization. Shipment updates are approved local projections. They never imply a carrier feed or confirmed Zoho transaction. Only request-linked support messages are in this scope. Invalid uploads fail closed when the isolated scanner or encryption key is unavailable.

Consented local RFQs and support requests persist an outbox event transactionally. The mock processor uses immutable event identifiers, bounded attempts, and persisted delivery state. It acknowledges identifiers only, with no network transport or customer payload reads. The local publication API accepts explicit, typed, customer-visible fields with a per-RFQ idempotency key. External synchronization, future provider field IDs, remote cutover and live accounting remain pending.
