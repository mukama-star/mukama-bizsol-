MUKAMA BIZSOL - ONLINE VERSION (Android, iPhone, computers)

WHAT THIS GIVES YOU
One business, many people, each with their own login. Everyone sees the business's entries live
on their own phone or computer. Roles are enforced by the online database, not just the screen:
- Cashier: adds income/expenses, sees only their own entries.
- Store keeper: adds goods received, sees only their own entries.
- Manager: sees everyone's entries live; can add entries only if the Director allows it.
- Director: everything, plus Settings, role permissions and the Subscription page.
The Director changes who can do what in Settings > "What each role can do".

SET-UP (about 15 minutes, free plan is enough to start)
1. Create a free project at supabase.com. Save the database password somewhere safe.
2. In Supabase: Authentication > Sign In / Providers > Email: switch OFF "Confirm email". Save.
3. In Supabase: SQL Editor > New query. Paste all of setup.sql, then Run. It should say Success.
3a3. MEMBER PORTAL AND PROFIT: run portal_profit_setup.sql last (after the four above). Run it BEFORE using this version.
3a2. SACCO / MICROFINANCE TYPE: run sacco_setup.sql last (after the other three), in a new query.
3a. OFFLINE ENTRY: paste offline_setup.sql into a new query and Run (after setup.sql and owner_setup.sql).
3b. OWNER SCREEN: Authentication > Users > Add user (your email + strong password, tick Auto Confirm).
   Open owner_setup.sql, change CHANGE_ME@example.com in the LAST line to your email, paste it all
   into a new query and Run. Then sign in with 'Owner sign in' on the first screen.
4. In Supabase: Project Settings > API. Copy the Project URL and the "anon public" key.
   Open config.js and paste them in. NEVER paste the "service_role" key anywhere in this app.
5. Upload every file in this folder to your HTTPS host (Netlify, Cloudflare Pages, etc.).
6. Open the site, tap "Create a new business", then sign in. Add a cashier under Staff.
7. Test with two devices: add a cashier entry, and watch it appear on the Manager's screen.
   Try a throwaway project first before real business data.

STAFF SIGN IN WITH: business code + username + password.

OWNER SCREEN (you)
- Businesses: approve new ones (with free trial days), suspend or reactivate.
- Payments: check the Mobile Money message, then approve or reject each submitted reference.
- Price: set the monthly price and the number customers pay to.
- New businesses start 'pending' and cannot record until approved. Unpaid or suspended businesses
  are locked from recording by the database (they can still read their data).
- You can see business names, people and payments, never a business's records.

SACCO / MICROFINANCE TYPE
- When creating a business, choose 'SACCO or microfinance'. The owner screen shows these as SACCO.
- Roles are renamed: Teller (savings, repayments), Loan officer (members, applications), Manager, Director.
- Members: account number, name, phone, ID, address, occupation, next of kin, savings, shares, statement.
- Savings: deposits and withdrawals (minimum balance rule), shares (cannot be withdrawn). Balances shown at once.
- Loans: application with guarantor and security, approval by someone else, payout less processing fee,
  monthly schedule (flat or reducing balance), repayments, late penalties, arrears, write-off.
- Reports: savings, shares, loans out, interest collected, fees, arrears and portfolio at risk.
- Expenses and other income are recorded in the Expenses tab (works offline like before).
- Money entries cannot be edited or deleted. Mistakes are fixed with a new entry.
- Members, savings and loans need internet. Member details are not kept on the phone for offline use.
- Interest is per month, repayments monthly. Weekly or daily schedules and group lending are not included.

MEMBER PORTAL (SACCO)
- Open a member and tap 'Create member login'. You get a temporary password to give to them.
- Members sign in with: business code + their member number (for example m0001) + password.
- A member sees only their own savings, shares, statement, loans and repayment schedule,
  plus whole-SACCO totals (members, savings, shares, loans out, interest). Never other members.
- Staff can reset a member's login password or switch the login off from the member's page.

PROFIT (shops and other businesses)
- When recording a sale, optionally enter the item, quantity and cost price each.
- Cashiers see their own entries with the cost they typed, but no profit figures.
- Managers and Directors see profit by item and overall in Reports. The Director can change who
  sees profit in Settings > 'See profit and item cost prices'.
- If you use cost prices, do not also record the purchase of those goods as an expense.

OFFLINE ENTRY
- Anyone allowed to add entries (cashiers, store keepers) can keep adding income/expenses and
  goods received with no internet. They are saved on the phone and upload by themselves when it
  is online again. 'Waiting to upload' shows on each one. Records keep the time they were typed;
  the server also records when they arrived, and the Director sees 'Entered offline' on them.
- Sign in once while online on each device. After that the app opens offline.
- Editing, deleting, Settings, Staff and payments need internet.
- If the server refuses an entry (for example the subscription expired), it shows 'Not accepted'
  with the reason, and the person can try again or discard it.
- The offline list is kept on that phone until uploaded. Signing out keeps unsent entries.
- After changing config.js, change the version name in sw.js so phones pick it up.

NOT DONE YET
- Anyone can still create a (pending) business account.
- No sign-in lockout after wrong passwords yet.
- Not tested against a live Supabase project by the author: report any error message you see.
