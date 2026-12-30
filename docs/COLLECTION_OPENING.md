# Opening a collection (v125)

**Rule:** a class collects money only when the SAILS Treasurer has opened a collection. The Class Treasurer only collects.

- A **collection is a charge** with an open/close switch. The SAILS Treasurer creates the charge for a class (Balances > New charge, "Open for collecting now" is ticked by default) and can **Open collecting** / **Stop collecting** at any time. Closing a charge also stops collecting.
- The **Class Treasurer** sees only open collections on the Desk, scans the student's QR (or picks the student from the list if the QR will not scan), ticks what is paid and records it. The Class Treasurer can no longer create, edit or delete charges, and cannot record a collection that is not on an open charge.
- **Fines** are not affected: a fine payment is tied to a violation and is still recorded as before.
- The database enforces it: `collections.open` (SAILS Treasurer only) is the only right that changes `collecting`; a guard trigger on `v2_entries` refuses a collection that does not point to an open charge of the same class.
- Charges that were open before v125 were switched to collecting, so nothing stops on the day it goes live.
- Not part of v125 (possible later): opening one collection for several classes at once, an alert to the Class Treasurer when a collection opens, a "who collected" report.

Files: `supabase/v125_collections_opened_by_sails_treasurer.sql`, `supabase/tests/collections_opened_by_treasurer.sql` (rolled-back test), `src/app/chargescope.js` (`isCollecting`, `collectStatus`), `src/app/views/balances.js`, `desk.js`, `treasury.js`.
