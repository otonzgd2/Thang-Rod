# UI design reference

The Flutter UI in `app/lib/` was written for this repository. Its look follows
the earlier ทางรอด design in `otonzgd2/Money-Anywhere`, used only as a visual
reference. No code from that project's app was copied.

## Reference material read

| Source (Money-Anywhere) | Used for |
| --- | --- |
| `docs/handoff/thang-rot-ui-refresh.md` | Screen list, colour values, five-tab order, rule that labels, amounts and status come from the API |
| `docs/mockups/index.html` | CSS variables (`--p #0b4fd6`, `--pd #0a3a9e`, `--pl #e8f0ff`, `--sky #6fd0fb`, `--cta #0a2a6b`, `--ink #0f172a`, `--mut #64748b`, `--bg #f4f7fc`, `--line #e6ebf2`, `--edge #d5dde8`), card radius 18, pill buttons, chips, the `.pill` mock badge colours |
| `docs/mockups/gov-services.html` | Hero gradient, warning colours (`--warn`, `--warnbg`, `--bad`, `--badbg`), fixed bottom CTA bar on detail pages |
| `docs/mockups/screenshots/task8-01-home-top.png`, `task8-03-home-ai-box.png` | Home: blue hero, summary card, "สิ่งแรกที่ควรทำ", "ถาม AI" box |
| `docs/mockups/screenshots/chat-03-connected-result.png`, `chat-04-question-progress.png` | Chat: blue header with "เริ่มใหม่", bot avatar row, inner result cards, composer |
| `docs/mockups/screenshots/task2-01-connect-thaid.png` | Mock ThaID page: step bar, large title, round logo, "ข้อมูลจากระบบ" card, two pill buttons |
| `docs/mockups/screenshots/task4-03-lane-rights.png`, `task4-05-lane-jobs.png` | Opportunities: header with search and district, lane tiles with counts, job cards |
| `docs/mockups/screenshots/task7-01-plans-list.png` | My plans: header with count, plan cards with category, status, next step and progress |
| `docs/mockups/icon-list.md` | Tab icons (house, message-circle, sparkles, clipboard-list, circle-user) mapped to Material icons |

## Assets

| File in this repo | Origin |
| --- | --- |
| `assets/thang-rot/app-logo.png`, `assets/thang-rot/thaid.png` | Already in the starter |
| `assets/thang-rot/ref/*.webp`, `assets/thang-rot/ref/logo_thaid.jpeg` | Copied from Money-Anywhere `docs/mockups/assets/web/` and `docs/mockups/assets/` |

## Data rules kept from the contract

- Amounts, statuses and labels are read from the API response. A baht figure
  appears only when the API sends a numeric value; otherwise the UI shows
  "รอตรวจยอด". Figures in the reference screenshots (for example ฿5,000) are
  not used.
- Every mock row shows `DEMO / MOCK`. Benefit cards always say they are not a
  confirmed entitlement.
- Chat replies, tool rows and pending actions come only from the live
  `AgentTurn`; there are no prepared answers.
- Illustrations are chosen from the item id or title text; they carry no data.
