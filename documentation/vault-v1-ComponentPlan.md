# The Vault — Component Plan (v1)

Ledjan's map for building v1, component by component. Update this as decisions change.

---

### main.jsx

**Responsibility:** Mounts the App into the #root div, wrapped in StrictMode(in development it help avoiding bugs by running extra checks), and loads the global styles
**Imports:** Strickmode, createRoot function, App.css, App.jsx
**State:** n/a
**Renders:** Entire App inside #root div.
**Talks too:**

### Login.jsx — built

**Responsibility:** Authenticate a user via Supabase Auth.
**Imports:** `supabase` (from `lib/supabaseClient.js`) — not a prop, a direct import.
**State:** `email`, `password`, `localError`.
**Renders:** email input, password input, submit button, error message on failure.

---

### App.jsx

**Responsibility:** Own the session and role, decide Login vs. the logged-in app.
**State:** `session` (via `onAuthStateChange` subscription, own `useEffect`), `role` (derived — second `useEffect`, dependency `[session]`, queries `profiles` for the current user's role via `.eq("id", session.user.id).single()`; `null` when logged out or on error, fail-safe not fail-open).
the effect runs once per page load and subscribes, and the callback runs on every auth change and stores the session
**Renders:** `<Login />` if `session` is `null`. Otherwise, the routed app — `role` passed to each route's element as a prop (e.g. `<Route path="/item/:id" element={<ItemDetail role={role} />} />`), since routed pages aren't direct children of `App.jsx` and can't receive props any other way.

---

### Screen.jsx

**Responsibility:** Shared shell for every logged-in page — logo, title, navigation, logout button. Absorbs the job originally proposed for a separate `AppScreen` — one component, not two.
**Receives (props):** `title`, `children`.
**Renders:** logo, header, nav with two `NavLink`s — **"Stock"** (`/`) and **"Sold"** (`/sold`) — whose `className` function (`tabClass`) receives `isActive` from React Router, logout button, then `{children}`.
**Display name:** Fetches the logged-in user's `display_name` from `profiles` itself. If it's null or the query fails, the name is simply omitted from the nav bar — not treated as an error.

---

### SearchBar.jsx — built (course project)

**Responsibility:** Capture search text and report it upward.
**Receives (props):** `onSearch` (callback).
**State:** `searchValue`.
**Renders:** label, text input.

---

### StockScreen.jsx — built, understood

**Status:** Complete. Filters by `status = 'in_stock'`, search via SearchBar, sorted newest-acquired first (ties broken by `created_at`, newest first), loading/error states, renders `<ItemCard>` grid. Two empty states: `inStock.length === 0` shows "No items in stock", otherwise "No items match". The Add Item link shows for `role === "admin"` only.

### ItemCard.jsx — built, understood (Claude Code assisted, explained back)

**Status:** Complete. Presentational only, no fetching except synchronous `getPublicUrl`. Deliberately omits `cost` even for admin — cost only shown on ItemDetail. Sold items show `Sold for {sold_price}`, and the listed price struck through (red) when it differs from the sold price.

---

### ItemDetail.jsx — built, fully understood (Claude Code assisted, explained back line by line)

**Status:** Core complete and verified understood — fetch, photo URL construction (and its two distinct failure modes), Mark as Sold + confirmation with stale-UI timing handled, Undo Sale, role-gated UI (`role === "admin"` for Edit/Delete visibility).
**Still to build:**

- ✅ 16 Nov 2026: `sold_price` input for both roles (controlled, pre-filled with `price`), validation in `validate()` with the `toNumericSoldPrice()` helper, and the admin below-cost warning (`confirmingBelowCost` flag: first tap warns, second tap saves)
- ✅ Seller discount limit: `useDiscount` hook, "Max discount / Lowest price" shown to non-admins, `VD001` mapped to a friendly message
- ✅ 27 Nov 2026: `validate()` refuses a sold price above the listed price, and `VD003` is mapped to a friendly message
- ✅ Edit (navigates to `/edit/:id` with the item in router state) and Delete (soft delete, then back to Stock) are wired
- ✅ Delete is a two-step button: first tap shows "Confirm delete?" and a Cancel button (`confirmingDelete`)

---

### useDiscount.js — built (16 Nov 2026)

**Responsibility:** Fetch the sellers' maximum discount percentage from `app_settings` (key `seller_max_discount_percent`) so any component can use it.
**Returns:** the percentage as a number, plus `isLoading` and `error`, same shape as `useItems` (exact names decided when built).
**Rules:** reset loading and error at the start of each fetch; convert the value with `Number()`; if the fetch fails the screen just hides the "lowest price" line, because the database is the real guard.

---

### SoldScreen.jsx — built, understood

**Status:** Complete. Mirror of StockScreen — filters `status === "sold"` instead of `"in_stock"`, sorts by `sold_at` instead of `acquired_at`, own SearchBar/filter instance, same loading/error pattern. Empty states: `sold.length === 0` shows "No items sold", otherwise "No items match". No Sold/Undo button here — those actions live exclusively on `ItemDetail`, reached by clicking a card, for consistency across both list screens.

---

### ItemForm.jsx — built, understood (formerly AddItem.jsx, generalized 21 Aug)

**Status:** Complete. One form for Add and Edit (no separate EditItem.jsx), tested end-to-end: validation, warnings, photo compression (max 1600px, about 1 MB) + upload, insert or update, errors mapped by Postgres error code, navigate on success.

**Shared add/edit design:**

- Gets the item from `location.state?.item` (set by `ItemDetail`'s Edit button) and the `id` from `useParams()`. If there is an `id` but no item (pasted link, new tab, bookmark), a `useEffect` sends the user to `/item/:id` with `replace: true`, and the component returns `null` until then.
- Every field's `useState` uses `item?.field || default` instead of a bare empty string, so the form is blank when adding, pre-filled when editing
- Photo validation becomes conditional: required only if neither a new `photoFile` nor an existing `item.photo_path` exists — editing doesn't force a re-upload
- `handleSubmit` branches on `item?.id`: truthy → `.update()` against that id; falsy → `.insert()` (the original add behavior)

**Validation:** name, code, price, category and expositor required; code is exactly 4 digits (`/^\d{4}$/`); price and cost have placeholders. **Error messages:** `23505` duplicate code, `23514` expositor range or category required (told apart by the constraint name in `error.message`), `42501` not authorized, anything else a neutral "Something went wrong, please try again".

---

### Open questions to resolve before/while building

- **Routing** — wired: `/`, `/sold`, `/item/:id`, `/add`, `/edit/:id`. Not built (v2): route guards for `/add` and `/edit/:id`, and a `*` 404 page. `vercel.json` rewrites every path to `/index.html` so direct links and refreshes work.
- **Mark as Sold confirmation** — built for both roles with a validated `sold_price` input; admin below-cost warning; seller discount display; `VD001` and `VD003` messages.
- **Delete** — built: soft delete (`status = 'deleted'`) with a two-step confirmation.
- **Parked for v2** — Stock/Sold filters, a share-link button, orphan photos after a failed save, `todayDate()` uses UTC, Cancel always goes to `/`.
