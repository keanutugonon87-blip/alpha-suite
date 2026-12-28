# Charges: the SAILS Treasurer chooses the class (v119 + Balances screen)

App (in this commit, works with or without v119): Balances now has a **Class** picker for SAILS officers (same choice as the Treasury screen), the SAILS Treasurer gets **+ New charge**, **Fund** and **Close/Reopen charge**, and a new charge saves the chosen class. A Class Treasurer is unchanged (own class filled in by the database).

Database: v119 (written, trialled and rolled back; NOT applied until the owner says "Approve v119"):
1. A SAILS officer must name the class of a new charge (before, it silently went to the class of the officer's own seat, 1-Alpha).
2. The class must be a class section.
3. The class of a charge cannot change once it has a collection or an excuse.
Not changed: who may record or delete charges, RLS, balances. Existing charges are untouched.
Files: `src/app/chargescope.js`, `src/app/views/balances.js`, `supabase/v119_charge_class_guard.sql`, `supabase/tests/charge_class_guard.sql`, `tests/chargescope.test.mjs`.
