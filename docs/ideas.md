# Ideas

Not planned yet. Each one says what it would teach, what it costs and what to check first.

## Demo bank: network security, reliability and Microsoft login

**Why:** Budget Tracker is one pod that only talks to itself. It has nothing to put a firewall between, nothing to cache and no login.

**What:** An invented bank with invented data. A small frontend, an API in two copies, Postgres, Redis, a fake outside partner for exchange rates, and an attacker pod that tries to reach everything. It starts out open and is secured step by step, with a failing test for each step:

1. Block all traffic between services, then open only what is needed.
2. Block outgoing traffic, except to the partner.
3. HTTPS for the browser, encryption between the API and Postgres.
4. A database user that cannot change tables or edit the audit log.
5. Cache balances in Redis, and never show an old one after a transfer.
6. Limit logins and transfers per user, across both copies of the API.
7. Kill a copy and deploy during a load test, without failed requests.
8. Switch off Redis, then Postgres, and decide what must keep working.
9. Log in with Microsoft Entra ID through SAML, set up with Terraform.

**Cost:** Not lighter than Budget Tracker, which uses 78 MB per environment. Roughly 400 MB more (estimate), so trim monitoring first (1.5 GB). The Microsoft login should be free, but Azure normally asks for a bank card.

**Check first:** Does the cluster enforce firewall rules in both directions? Does the free Entra ID tier allow SAML for a custom app? SAML also needs HTTPS, so step 3 comes before step 9.

## Run the app on OpenShift

**Why:** Show one chart running on two platforms. OpenShift gives containers a random user ID and uses Routes, and the chart does not allow for either yet.

**Cost:** A full local OpenShift needs 10.5 GB of memory, too much next to this cluster. The free Red Hat Developer Sandbox avoids that.

**Check first:** The current limits of the Sandbox, and whether the chart starts without its fixed group ID.
