# Functional staging acceptance

**11 December 2026**

Deployed application `bb261be240bddec22f2c44443d31ebb269121672`. Approved UI `UI-APPROVED-V1` points to `810ba6d38f125da9e6f8251d5f45cfe0184f76d8`.

## Authentication closeout

**Owner approval recorded on 11 December 2026.** The owner accepted functional staging authentication and confirmed that `UI-APPROVED-V1` remains frozen.

**Accepted for the deployed Flutter browser session.** The authorized supplier completed sign-in and `/auth/login` and `/me` returned 200. Edge confirmed the cookie was Secure, HttpOnly, SameSite=Strict and scoped to `/api/v1/auth`. The refresh secret was absent from the JSON response. A full Flutter reload returned 200 from refresh and `/me`, then issued a different refresh cookie.

A browser cookie set to a past expiry was discarded and reload returned 401. The server's natural absolute session lifetime was not elapsed during this run. The earlier targeted backend contract test covered the expired backing-session response. Flutter sign-out returned 204 and removed the cookie. The previous access token and a replay of the exact revoked refresh cookie each received 401, and neither the immediate reload nor the replay restored the session.

**Remaining verification for production readiness.** Start a dedicated synthetic browser session on functional staging and record its issuance time in UTC. Keep the isolated browser profile available for the entire configured seven-day absolute lifetime. Restore the same session shortly before expiry, then attempt restoration again just after the original deadline. Expect HTTP 200 before expiry and HTTP 401 after expiry, cookie removal, and no authenticated profile. Record only timestamps, HTTP statuses, request IDs and the deployed revision. Use natural elapsed time without editing staging session records or changing expiry settings. This is a separate check from the accepted browser-cookie expiry and revocation tests.

## Functional completion checkpoint

The following changes passed local checks. Keep the deployed classifications in the acceptance matrix until the relevant workflows pass in functional staging.

| Batch | Implemented | Evidence and remaining acceptance |
| --- | --- | --- |
| Commercial discovery and freight | Exporter results link to Community purchase requests with selected market, sector and a textual product search. Provider listings for CAT-04/05/07/08/09/10/11/12/14/17/18 reuse the public directory. CAT-12/17 supply an eligible, explicitly confirmed company to the existing freight request workflow. | The provider widget checks passed country filtering, pagination and opening the draft path. Freight tests passed rejection of mixed targets, unavailable providers and Leopard requests, idempotency and the existing organization invite path. Complete the cross-role quotation, shipment and tracking workflow with reviewed synthetic providers on functional staging. |
| Regulatory and specialist publishing | Catalog references support CSV/XLSX drafts, independent review, retirement, exact scope lookup, effective dates and bilingual sourced results. CAT-19 links to the existing landed cost workspace and CAT-35 displays approved learning references. CAT-29 keeps tracking identifiers out of reference searches. Calculator rule publishing covers CAT-03/27/30/31/34 with the same runtime validation as the calculators. | Five backend tests passed for previews, duplicate rejection, unpublished drafts, safe projection, independent review and overlapping editions. Approved source material and deployed browser verification remain pending. |
| Container planning | CAT-16 adds bounded grouped-package floor layouts compatible with the door and offered container geometry. | Flutter tests exercised bilingual results and geometric constraints. Validating stacking, weight distribution, axles and securing remains specialist work. |

The staging upgrade uses two additive migrations. The release helper backs up the existing web assets, Nginx configuration and database, and records the previous API image for rollback. The seven-day session observation still requires a dedicated synthetic browser session and a recorded issuance event.

### 12 December 2026 follow-up

- CAT-08 and CAT-11 can start a road quotation draft from a provider profile. Directory-selected carriers remain subject to public company eligibility, verified provider membership and explicit recipient confirmation. The backend rejects road-only companies for air and sea drafts.
- CAT-29 links to the organization-scoped freight tracker and its existing Leopard shipment details. CAT-32 links directly to the public Community purchase feed alongside export opportunities.
- Six targeted Flutter tests and the road-carrier backend regression passed locally. Reviewed route and carrier records, general carrier tracking feeds, and deployed acceptance remain open.

### Specialist and job workflows

- CAT-04, CAT-05, CAT-07 and CAT-18 now open service-specific freight drafts from eligible provider profiles. Submission uses the existing explicit recipient confirmation and requires the corresponding service in the draft.
- CAT-22 connects special cargo preparation to the existing freight draft, carrying the cargo description and package groups. Permit decisions still require authorized jurisdictional evidence.
- CAT-24 filters the live jobs feed by on-site, remote or hybrid work mode. The same filter scopes pagination, and protected importer profiles are excluded from filtered results.

### Support, representation, events and learning

- CAT-06, CAT-14 and CAT-15 use category-scoped published company discovery and the existing consent-based inquiry flow. CAT-14 adds service scope to its territory and source filters. CAT-15 validates the exact event date independently of the publication window.
- CAT-20 requires an exact jurisdiction, product and service match. It returns current, approved, non-synthetic source references only and shows an unsupported state for unmatched scopes.
- CAT-35 links its reviewed library to a dedicated category-scoped consulting provider search. The existing inquiry and messaging permissions apply.

These workflows await reviewed listings and source material where applicable. The existing acceptance classifications continue to reflect deployed evidence.

The supplier received 403 from billing administration and moderation. A real synthetic importer organization and protected company profile returned 404 to the supplier. The public importer category returned zero rows and cross-organization Leopard access returned 404. Existing staff MFA was not reenrolled or changed. Supplier rotation and the Mailpit lifecycle remain accepted on the owner-confirmed helper evidence.

Key request IDs are recorded here for correlation:

| Check | HTTP | Request ID |
|---|---:|---|
| Flutter sign-in | 200 | `de456155-8736-4d06-b230-ae9a817e29bb` |
| Flutter profile after sign-in | 200 | `bded5ddb-f760-4207-b2bd-d43d50931a06` |
| Expired browser cookie | 401 | `226b9a02-e342-41b9-9fa0-e6f6f306d64c` |
| Restored Flutter profile | 200 | `590b64d4-a85e-4a20-aecb-32e7e6724f70` |
| Flutter logout | 204 | `9b5637c6-e922-43d0-aa1c-1bec98ec5fda` |
| Revoked access token | 401 | `99823649-4563-4830-afe3-23424415077f` |
| Replay of revoked refresh cookie | 401 | `a1b0aa48-08b2-4dfd-85ca-81bbd1b00568` |

## Evidence and classification

- **UI** identifies a new Flutter interaction test entered through the actual catalog card. Each of the 35 tests performed a service-specific action or verified its deliberate unavailable state using synthetic fixtures. [35-case run](../build/service-workflow-final.log) · [Test source](../build/service_workflow_acceptance_test.dart)
- **Live** identifies a current functional staging response. These checks observed existing records and scoped rule resolution. [Public reads](../build/service-staging-public.jsonl) · [Authorized reads](../build/service-staging-private.jsonl) · [Calculator responses](../build/service-staging-calculators.jsonl)
- **Deployed UI** opened the live catalog and selected Egypt in Import by Country. The browser observed HTTP 200 for both the catalog and the Egypt import product request. [Browser trace](../build/service-staging-browser.log)
- **QC-09** identifies earlier authenticated acceptance retained for Directory/M7, freight, Leopard, quotations and mock workflows. Current service checks do not repeat the publication, messaging or freight mutations. [QC-09 evidence](QC09_MVP_ACCEPTANCE.md)
- **A** means fully functional within the stated scope. **B** means the working workflow needs verified data for launch. **C** means an external API or provider is required. **D** means the service workflow is incomplete. **P0** is essential for commercial launch, **P1** is the next delivery tier, and **P2** is later or integration-dependent.

## 35-service acceptance matrix

The primary classifications are **2 A, 9 B, 6 C and 18 D**.

| Service | Class / Priority | Available actions and actual evidence | Connectivity and data | Missing functionality and required next action |
|---|---|---|---|---|
| CAT-01 Importers | B / P0 | UI submits a directory query and displays the empty state. Live public importer search returned zero and the protected synthetic importer profile returned 404 even with supplier authorization. QC-09 covered authorized contact and consent. | Directory, Trade Explorer and consent-backed Community APIs. Protected identities remain absent from public records. | Publish verified, eligible demand and reviewed market evidence through authorized discovery. Validate consent-to-contact on fresh synthetic actors before launch. |
| CAT-02 Exporters | B / P0 | UI submits a directory query. Live exact HS 100590 with Egyptian export and sector filters returned four companies and one published product. Both profile endpoints returned 200. | Directory and search APIs serve synthetic published profiles and product provenance. | Publish verified supplier, product and reviewed trade records. Validate complete search → profile → permitted contact with reviewed fixtures. |
| CAT-03 Cars and Vehicles | B / P1 | UI blocked incomplete step and exposed the electric power field. Live eligibility and customs APIs returned `NO_VERIFIED_RULE` for the sample scope. | Vehicle wizard and rule endpoints operate. Current rule data did not cover the tested vehicle. | Publish reviewed jurisdiction, exemption, rate and document rules with effective dates. Validate complete positive and missing-rule cases. |
| CAT-04 Insurance | D / P1 | UI accepted country, cargo and service inputs and returned verified data unavailable. | Local lookup only. No insurance provider records returned. | Implement provider and policy-scope directory plus permitted quote handoff with verified territorial and coverage data. |
| CAT-05 Inspection, Monitoring and Quality | D / P1 | UI submitted jurisdiction, specialty and service filters and showed unavailable. | Local lookup only. No licensed inspection or accreditation records returned. | Add reviewed service, accreditation and certificate scope, source dates and validation states. |
| CAT-06 Exporter Support Organizations | D / P1 | UI submitted market and source filters and showed unavailable. | Local lookup only. No authoritative organization or scheme records returned. | Connect a curated source registry with organizations, eligibility, funding windows and contact channels. |
| CAT-07 Customs Yards and Warehouses | D / P1 | UI submitted service area, licence and service scope and showed unavailable. | Category lookup is local. No facilities or capacity data returned. | Connect eligible facility profiles, permits and supported services. Expose capacity only from a verified source. |
| CAT-08 Domestic Transport | D / P1 | UI submitted service area, destination and equipment filters and showed unavailable. | Local lookup only. No route or equipment provider records returned. | Build a domestic carrier directory and connect eligible results to freight requests. |
| CAT-09 Shipping Lines and Vessels | C / P1 | UI submitted port, destination, carrier and date and showed unavailable. Separate sea DG preparation entry exists. | Local shipping lookup. No carrier schedules or vessel capacity source. | Integrate licensed schedule and vessel data with source dates and coverage. Keep carrier booking gated until supported. |
| CAT-10 Airlines and Air Cargo | C / P1 | UI submitted airport, destination and carrier and showed unavailable. Separate air DG preparation entry exists. | Local air-cargo lookup. No licensed airline or schedule feed. | Integrate licensed carrier, route and service data. Verify availability without claiming booking capability. |
| CAT-11 International Road Transport | D / P1 | UI submitted jurisdiction, destination and equipment and showed unavailable. Separate road DG preparation exists. | Local route lookup. No cross-border coverage or operator records returned. | Build reviewed route and provider directory with border, equipment and documented coverage. |
| CAT-12 Freight Forwarders | D / P0 | UI submitted route and service scope and showed unavailable. The separate CAT-27 freight request flow is available. | Local forwarder lookup has no connected eligible provider search. | Connect reviewed forwarder profiles and link eligible results to the existing freight quote flow. |
| CAT-13 Express Shipping and Post | C / P2 | UI submitted origin, destination and product scope and showed unavailable. | No courier rate, delivery or tracking integration. | Select a provider or aggregator and verify rate basis, coverage and tracking with synthetic shipments. |
| CAT-14 Commercial Representation | D / P2 | UI submitted country, service area and source and showed unavailable. | Local lookup only. No verified representatives returned. | Implement representative profiles with rights, territory, service and vetted contact rules. |
| CAT-15 Exhibitions and Events | D / P2 | UI submitted country, product, organizer and date and showed unavailable. | Local lookup only. No event calendar or organizer records returned. | Add a curated event dataset with verified organizer, sector, dates, location and expiration. |
| CAT-16 Containers, Containerization and Stowage | D / P1 | UI entered dimensions and package group, reported individual door fit, then flagged an exceeded payload. | Standalone local calculator using user measurements. | Combined stowage, load distribution and securing remain unassessed. Define scope and validate a packing model before claiming combined loading support. |
| CAT-17 Customs Clearance | D / P0 | UI submitted jurisdiction, entry point and licence type and showed unavailable. | Category lookup is local. No broker licensing or scoped offer data returned. | Connect eligible licensed brokers and approved scope, then link them to quotes and document requirements. |
| CAT-18 Packaging and Supporting Equipment | D / P1 | UI submitted cargo, equipment and service scope and showed unavailable. Related DG tools remain reachable. | Local lookup only. No supplier or certified packaging records returned. | Add reviewed packaging products, equipment, certification references and supplier linkage. |
| CAT-19 Customs Platforms and Procedures | D / P0 | UI submitted jurisdiction, procedure and source and showed unavailable. | No connected authoritative procedure registry. | Publish official versioned guidance and portal links for initial launch jurisdictions. |
| CAT-20 Intelligent Trade and Logistics Advisor | D / P2 | UI submitted jurisdiction, product and service scope and showed unavailable. | Local scope form. No advisory engine or reviewed answer data. | Define grounded sources, evaluation and regulatory limits before enabling assistance. |
| CAT-21 Personal Baggage and Relocation | D / P2 | UI submitted destination, cargo scope and date and showed unavailable. | Local lookup only. No eligibility or relocation providers returned. | Publish reviewed baggage and relocation rules with mode, threshold and effective-date coverage. |
| CAT-22 Special Imports and Non-Standard Shipments | D / P1 | UI submitted destination, permit and product scope and showed unavailable. Separate preparation worksheets remain available. | Local lookup, with no connected permit or approval workflow. | Implement a reviewed permit checklist and authorized handoff by jurisdiction and shipment type. |
| CAT-23 Personal Imports and E-Commerce | D / P2 | UI submitted destination, product and service scope and showed unavailable. | No destination thresholds or associated checkout or customs source. | Ingest verified destination, value, goods and exemption rules. Test threshold boundaries and unsupported cases. |
| CAT-24 Jobs and Expertise | B / P1 | UI selected a specialty and opened a sample role detail. Live Community job feed returned 200 and zero jobs. | Connected Community publishing and listing APIs. No published synthetic job in the tested feed. | Seed a scoped synthetic job for current publish, search and expiry acceptance, then publish verified jobs. |
| CAT-25 Time and Meetings | A / P1 | UI converted Cairo wall time to 12:30 UTC and rejected invalid input. | Standalone time-zone and local meeting preparation. No external account or calendar needed for this scope. | Keep supported zones current. Calendar scheduling is outside the accepted worksheet scope. |
| CAT-26 Currencies and Financial Information | C / P1 | UI submitted currency pair, date and source and showed unavailable. | No licensed current or historical FX source connected. | Connect a rights-cleared rate provider with timestamps, stale-rate handling and manual fallback. |
| CAT-27 Shipping Costs and Quote Requests | B / P0 | UI saved Cairo–Amman draft. Live authenticated freight organization and scoped list returned 200. QC-09 covered consent, quote and Leopard workflows. Live freight-cost API returned `NO_VERIFIED_RULE`. | Freight and Leopard APIs are connected. Own request list was empty for this supplier. The tested route has no verified reference rate. | Validate a full synthetic browser request → consent → quote → tracking scenario. Load approved rates and retain quote isolation and mock integration gates. |
| CAT-28 Trade Terms and Payment Methods | A / P1 | UI displayed documentary-credit guidance and the contractual responsibility boundary. Earlier calculator evidence covers Incoterm-compatible transport selection. | Local guidance and trade calculation inputs. Settlement is outside this guidance scope. | Keep named-place, edition and payment guidance reviewed and versioned. |
| CAT-29 Shipment and Container Tracking | C / P1 | UI submitted a synthetic carrier and tracking reference and showed unavailable. Separate authorized Leopard tracking exists. | Local carrier reference lookup. No general carrier tracking feed. | Integrate a carrier event source with freshness and mapped status. Preserve existing Leopard visibility boundaries. |
| CAT-30 Carbon Footprint and CBAM | B / P1 | UI calculated 40 kg CO₂e from explicit source, date, mass, distance and user factor. Live CBAM rule endpoint returned `NO_VERIFIED_RULE`. | Local estimate and connected reference calculator. No reviewed factor for the tested scope. | Publish reviewed factors, boundaries and effective dates. Verify calculation provenance before offering regulated reporting. |
| CAT-31 Customs, Taxes and Landed Cost | B / P0 | UI blocked incomplete inputs, then completed the synthetic scenario at 468.00. Live landed-cost API returned `NO_VERIFIED_RULE` for the tested HS and jurisdiction. [Completed scenario](../build/service-workflow-landed-cost.log) | Calculator API is connected. Tested scope lacks a usable rule. | Publish reviewed tariff and tax rules with dates and basis. Validate totals, partial duties, currency inputs and expired-rule behaviour. |
| CAT-32 Export Opportunities, Purchase Requests and Markets | B / P0 | UI opened a sample market opportunity with reporting. Live opportunity feed returned 200 and zero posts. Supplier organization list returned one; contact list returned zero. QC-09 covered authorized targeted communication. | Community, consent and Trade Explorer APIs are connected. Current public opportunity feed is empty. | Add reviewed launch scope and synthetic end-to-end opportunity, contact, consent and reply acceptance. Keep M7 identities protected. |
| CAT-33 Dangerous Goods and Special Shipments | C / P1 | UI entered synthetic oversized cargo and route, added a package group and opened the container planner. DG preparation is separate from verified acceptance. | Local preparation and a verified-rule lookup surface. No licensed DG decisions demonstrated. | Obtain authoritative rules and qualified provider review before offering classification or acceptance claims. |
| CAT-34 Cold Chain and Cargo Temperature | B / P1 | UI rejected an inverted chilled range. Live cold-chain rule endpoint returned `NO_VERIFIED_RULE`. | Local worksheet and connected reference lookup. No reviewed protocol found for the tested scope. | Publish verified commodity protocols and date coverage. Treat logger telemetry as a separate integration. |
| CAT-35 Academy, Library and Consulting | D / P2 | UI displayed source-checking guidance and opened consulting specialty preview. | Local guide content. No enrollment, structured library or consulting booking workflow. | Publish reviewed learning content and decide which enrollment and consulting workflows belong in launch scope. |

## Implementation order

1. **P0 commercial acceptance.** Publish reviewed exporter, product, eligibility and market sources for CAT-01/02/32. Run fully scoped synthetic browser scenarios for exporter/importer → company/product → authorized contact → Community message, including refusal and isolation. Preserve the current M7 conditions and remove synthetic publication fixtures from production plans.
2. **P0 freight and customs.** Finish the provider, broker and procedure workflows for CAT-12/17/19. Load approved rates and rules for CAT-27/31, then run consented quote request, customer quotation, tracking and expiry in a synthetic browser session. Keep documents, scanner-dependent publication and live Zoho gated.
3. **P1 verified data.** Publish vehicle eligibility, tariff, CBAM, cold-chain and job data, then implement operational directories and event records. Classify unavailable source scopes honestly and retain local calculators and preparation workflows where they already work.
4. **Provider and deferred work.** Start licensed shipping, air cargo, courier, FX, tracking and DG procurement with an explicit rights and coverage review. Deliver remaining nonessential lookup, advisory and learning workflows by the matrix priority.

Trade Explorer returned 200 for Egypt import and export products, with 20 synthetic rows each. Feed Hub's Egyptian maize company query returned zero. Community returned two public synthetic records, private messages returned an empty authorized contact list, and Leopard rejected a cross-organization read. Current coverage of those empty interfaces does not establish successful new posts, counterpart replies, consented freight submission, quotation issuance or carrier dispatch. These are the focused next browser scenarios. Production email and external integrations remain disabled.
