# Opening a collection (v125)

**Rule:** a class collects money only when the SAILS Treasurer has opened a collection. The Class Treasurer only collects.

- A **collection is a charge** with an open/close switch. The SAILS Treasurer creates the charge for a class (Balances > New charge, "Open for collecting now" is ticked by default) and can **Open collecting** / **Stop collecting** at any time. Closing a charge also stops collecting.
- The **Class Treasurer** sees only open collections on the Desk, scans the student's QR (or picks the student from the list if the QR will not scan), ticks what is paid and records it. The Class Treasurer can no longer create, edit or delete charges, and cannot record a collection that is not on an open charge.
- **Fines** are not affected: a fine payment is tied to a violation and is still recorded as before.
- The database enforces it: `collections.open` (SAILS Treasurer only) is the only right that changes `collecting`; a guard trigger on `v2_entries` refuses a collection that does not point to an open charge of the same class.
- Charges that were open before v125 were switched to collecting, so nothing stops on the day it goes live.
## Follow-ups (v126 applied 31 Dec 2026, and app)
- **All classes:** when the SAILS Treasurer makes a charge, the class list starts with "All classes". It creates one charge per class, all opened if "Open for collecting now" is ticked. **Open in all classes** / **Stop in all classes** switch every open charge with the same title and amount at once.
- **Alerts (v126):** the person seated as treasurer of a class gets a notification (history and push) when a collection for that class opens or stops. Nothing is sent for maintenance changes or when `collecting` does not change.
- **Collected by:** on a charge, a card lists who recorded payments, how many and how much (voided and rejected excluded). The Excel export has the same list on a second sheet.

Files: `supabase/v125_collections_opened_by_sails_treasurer.sql`, `supabase/tests/collections_opened_by_treasurer.sql` (rolled-back test), `src/app/chargescope.js` (`isCollecting`, `collectStatus`), `src/app/views/balances.js`, `desk.js`, `treasury.js`.
