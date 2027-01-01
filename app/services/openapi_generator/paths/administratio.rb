class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « administratio » : Administratio (pièces,
    # grand livre, notes km, membres et envois en masse, barème, AG, comptoir,
    # structures), Financio (dépenses prévues) et Adminland (fusion de personnes).
    # Chemins relatifs à /api/v1. Un chemin déjà décrit au littéral central y
    # garde ses verbes : les modules s'y ajoutent verbe par verbe.
    module Administratio
      def self.paths
        administratio_records
          .merge(administratio_ledger)
          .merge(administratio_reconciliation)
          .merge(administratio_mileage)
          .merge(administratio_members)
          .merge(administratio_counter)
          .merge(financio_and_adminland)
          .merge(administratio_deadlines)
          .merge(administratio_cash_register)
          .merge(administratio_suppliers)
      end

      def self.param(name, type, description = nil, location: "query", required: false, format: nil)
        schema = { "type" => type }
        schema["format"] = format if format
        p = { "name" => name, "in" => location, "schema" => schema }
        p["required"] = true if required
        p["description"] = description if description
        p
      end

      def self.administratio_records
        {
          "/administratio/expenses/{id}" => {
            "delete" => {
              "summary" => "Delete an expense of the current hub (same gesture as the Administratio screen): 422 fiscal_year_closed when dated in a closed fiscal year, 422 undeletable while reconciled with a movement; " \
                           "the whole piece, its receipts and the reason stay in the journal, its number is never reused",
              "parameters" => [ param("reason", "string", "Deletion reason — required once the piece is numbered (piece_reference); kept in the journal with the whole piece") ]
            }
          },
          "/administratio/expenses/{id}/documents/{attachment_id}" => {
            "delete" => {
              "summary" => "Remove ONE receipt from an expense (attachment id from `documents[].id`); the others stay. The file is kept and logged in the journal",
              "parameters" => [ param("attachment_id", "integer", location: "path", required: true) ]
            }
          },
          "/administratio/revenues/{id}" => {
            "delete" => {
              "summary" => "Delete a revenue of the current hub (same gesture as the Administratio screen): 422 fiscal_year_closed when dated in a closed fiscal year, 422 undeletable while reconciled with a movement; " \
                           "the whole piece, its receipts and the reason stay in the journal, its number is never reused",
              "parameters" => [ param("reason", "string", "Deletion reason — required once the piece is numbered (piece_reference); kept in the journal with the whole piece") ]
            }
          },
          "/administratio/revenues/{id}/documents/{attachment_id}" => {
            "delete" => {
              "summary" => "Remove ONE receipt from a revenue (attachment id from `documents[].id`); the others stay. The file is kept and logged in the journal",
              "parameters" => [ param("attachment_id", "integer", location: "path", required: true) ]
            }
          },
          "/administratio/sales_invoices" => {
            "get" => {
              "summary" => "The sales invoices table of Administratif, newest first, without pagination: the whole filter up to `cap` (5000), " \
                           "`capped` beyond. Returns counts {draft, issued} and count_all on the search (before the tab), and totals over the whole " \
                           "filter {count, amount_excl_vat_cents, total_incl_vat_cents, issued_incl_vat_cents}, credit notes subtracted. Each row is " \
                           "drawn with no per-row call: number, label, buyer_name, structure {id, name}, pole {id, name}, dates, amounts and " \
                           "signed_total_incl_vat_cents, sent, delivery_channel, delivery_status, received (its revenue is cashed), fiscal_locked, " \
                           "edit_fields (title, due_date on a draft, by PATCH). Lines, VAT breakdown, blockers and PDF are on the record (GET {id}). " \
                           "A draft has no number; issuing takes the structure's next legal number (continuous sequence), freezes the client, " \
                           "creates the revenue (or completes `revenue_id`) and produces the PDF",
              "parameters" => [ param("status", "string", "draft | issued"), param("q", "string", "client, title or number") ]
            },
            "post" => {
              "summary" => "Create a draft invoice. `lines`: [{description, quantity, unit_price_cents or unit_price_euros, vat_rate, position}], " \
                           "ordered by `position`; `kind: \"section\"` makes a separator line (title only, no quantity, price or VAT, not sent on Peppol). " \
                           "`kind: \"advance\"` deducts an advance already invoiced or received: positive unit price, negative net amount at its VAT rate, " \
                           "optional `advance_revenue_id` (a revenue of the same hub and client, see `advances`; otherwise 422 invalid); on Peppol it travels as a negative quantity and " \
                           "cites the advance invoice in `invoiceReferences`. Issuing is refused while a VAT base would be negative, or when an advance " \
                           "is already deducted by an issued invoice beyond what remains. " \
                           "`unit_price_euros` is read like the screen (\"1 234,56\", \"1.234,56\", at most 2 decimals): an unreadable price " \
                           "(\"1.234\", \"douze\") is refused with 422 montant_illisible, never saved as 0. " \
                           "`from_revenue_id` prefills client, title and one line per VAT rate from a revenue already in the books (its amounts never change)",
              "parameters" => [ param("from_revenue_id", "integer", "invoice a revenue already in the books") ]
            }
          },
          "/administratio/sales_invoices/advances" => {
            "get" => {
              "summary" => "Advances that can be deducted for a client: its revenues of this hub (not draft, positive total, 50 newest) with something " \
                           "LEFT to deduct (advance lines of issued invoices citing it are subtracted, those of issued credit notes on them added back), " \
                           "each with ready-made `lines` for the remainder (`kind: \"advance\"`, one per VAT rate, `advance_revenue_id`) to add to a draft's `lines`",
              "parameters" => [ param("contact_id", "integer", "the client", required: true),
                                param("invoice_id", "integer", "the draft being written: its own revenue is left out"),
                                param("prices_include_vat", "boolean", "unit prices incl. VAT when the draft is entered incl. VAT") ]
            }
          },
          "/administratio/sales_invoices/{id}" => {
            "get" => { "summary" => "The record of the v1 drawer: the whole invoice (lines, VAT breakdown, buyer, delivery, issue_blockers, " \
                                    "send_blockers), plus structure, pole, contact, revenue {id, name, received, url}, credited_invoice, credit_notes, " \
                                    "creditable_cents, issue_blocker_codes (named, fiscal_year_closed included), send_blocker_codes (not_issued, no_email, " \
                                    "not_configured, no_company, no_route), the delivery panel (sent_by {id, name}, delivery_checked_at, direct_email: " \
                                    "true when the client has no enterprise number and gets the PDF by email from My Semisto), pdf_path (served by Rails with the " \
                                    "screen session: the draft preview or the issued file), fiscal_locked, edit_fields and the allowed actions " \
                                    "(deliver: issued with no send blocker; refresh_delivery: a Recommand document exists)" },
            "patch" => { "summary" => "Change a draft (lines with `id` are updated, `_destroy: true` removes one). 422 issued_invoice_frozen once issued" },
            "delete" => { "summary" => "Delete a draft (no number was taken). 422 issued_invoice_frozen once issued: correct it with a credit note" }
          },
          "/administratio/sales_invoices/{id}/issue" => {
            "post" => { "summary" => "Issue a draft: legal number, frozen client, revenue created (or the linked one completed), PDF attached to both. " \
                                     "422 not_issuable with `blockers` (named: not_draft, no_lines, no_total, no_client, no_address, no_credited_invoice, " \
                                     "exceeds_credited, no_iban, advance_exceeds, advance_already_deducted, date_anterieure: the issue date is earlier than the structure's last issued invoice or credit " \
                                     "note, numbering follows dates; date_future: an issue date after today) and their messages; 422 fiscal_year_closed when the issue date (today if none) falls " \
                                     "in a closed fiscal year of the structure: nothing is numbered. The screen and the API share these checks" }
          },
          "/administratio/sales_invoices/{id}/deliver" => {
            "post" => { "summary" => "Send an issued invoice to the client through Recommand.eu: over Peppol when the client's enterprise/VAT number is " \
                                     "registered there (email fallback to the contact's address), by email with the PDF otherwise. Sending again is allowed. " \
                                     "422 not_sendable with the reasons; 502 recommand_error with Recommand's validation messages, or email_error when the direct email (client without VAT number, sent by My Semisto instead of Recommand) failed" }
          },
          "/administratio/sales_invoices/{id}/credit_note" => {
            "post" => { "summary" => "Create a DRAFT credit note for an issued invoice: same client, title, price mode and lines (adjust or remove lines " \
                                     "to credit only part of it, then issue). It takes its number in the same continuous sequence as invoices; issuing it " \
                                     "creates a negative revenue. 422 not_creditable with reason draft | credit_note (only an issued invoice is credited)" }
          },
          "/administratio/sales_invoices/{id}/duplicate" => {
            "post" => { "summary" => "Create a new DRAFT invoice from an existing one (draft or issued): same client, structure, pole, title, buyer reference, " \
                                     "note, price mode and all lines with their prices. No number, no dates, no revenue: they come at issue. " \
                                     "422 not_duplicable for a credit note" }
          },
          "/administratio/invoice_email_templates" => {
            "get" => { "summary" => "The messages that go with a sales invoice sent by email (client not on Peppol, or Peppol fallback): one per structure " \
                                    "and optionally one per pole, which wins for that pole's invoices. Also returns the default subject/body and the " \
                                    "`variables` usable as {name} in both (document, client, type, numero, objet, montant, echeance, paiement, iban, communication, structure, pole)" },
            "put" => {
              "summary" => "Write the message of a structure (no pole_id) or of a pole within it: subject (text) and body (HTML). Creates it or replaces it",
              "parameters" => [ param("structure_id", "integer", required: true), param("pole_id", "integer", "omit for the structure's general message"),
                                param("subject", "string", required: true), param("body", "string", "HTML") ]
            },
            "delete" => {
              "summary" => "Remove a structure's or a pole's message: its invoices fall back to the more general one (pole → structure → default text)",
              "parameters" => [ param("structure_id", "integer", required: true), param("pole_id", "integer") ]
            }
          },
          "/administratio/sales_invoices/{id}/mark_sent" => {
            "post" => {
              "summary" => "Record that an issued invoice was sent to the client outside My Semisto (e.g. by the user's own email): nothing is sent. " \
                           "Sets sent_at to `sent_on` (default today, not in the future, not before the issue date) and delivery_channel `manual`, " \
                           "with no delivery status. Can be called again to change the date. 422 invoice_not_issued (a draft), 422 already_sent " \
                           "(with delivery_channel: sent by My Semisto), 422 invalid_date",
              "parameters" => [ param("sent_on", "string", "YYYY-MM-DD, default today") ]
            }
          },
          "/administratio/sales_invoices/{id}/unmark_sent" => {
            "post" => { "summary" => "Undo a manual `mark_sent` (the invoice is back to not sent). 422 not_manual when it was really sent by My Semisto" }
          },
          "/administratio/sales_invoices/{id}/refresh_delivery" => {
            "post" => { "summary" => "Read the delivery status again from Recommand.eu (also done hourly while pending)" }
          },
          "/administratio/billit_invoices" => {
            "get" => {
              "summary" => "Invoices to process, in both directions (the table keeps its historical Billit name; Billit was removed on 2026-10-29). Purchases received via Peppol arrive " \
                           "from the Recommand.eu inbox (hourly), pending until someone handles them. Sales (`direction: income`, Billit history only): create the revenue (convert) or attach to an existing revenue (attach) — often the receipt of a payment " \
                           "already in the books (Stripe registration, counter sale). Purchases (`direction: cost`, often received via Peppol): create the expense " \
                           "or attach to an existing expense (typically one created from the bank statement, waiting for its receipt), or ignore",
              "parameters" => [ param("status", "string", "pending | converted | attached | ignored"), param("direction", "string", "income | cost") ]
            }
          },
          "/administratio/billit_invoices/{id}" => {
            "get" => { "summary" => "One invoice to process, with `candidates`: for a sale, the revenues it most resembles (same amount incl. VAT, no invoice link, closest date; " \
                                    "a cited invoice number first); for a purchase, the expenses scored like the Rapprochement proposals (score, niveau, raisons, alertes). " \
                                    "A purchase carries the supplier (VAT number, email, country) and `vat_groups` (one per VAT rate, in cents)" }
          },
          "/administratio/billit_invoices/{id}/convert" => {
            "post" => { "summary" => "Create the revenue (sale) or the expense (purchase) from a pending invoice, with its amounts as is and its PDF. " \
                                     "A purchase also gets the invoice's VAT rates (one line per rate when several) and its supplier contact, found by VAT number or name, " \
                                     "or created as an organisation. 422 already_processed" }
          },
          "/administratio/billit_invoices/{id}/attach" => {
            "post" => {
              "summary" => "Attach a pending invoice to an existing revenue (sale) or expense (purchase) of the hub: the piece gets the PDF and the invoice id. " \
                           "A revenue's amounts do not change; an expense also gets the supplier contact when it has none and, when its amount incl. VAT is exactly " \
                           "the invoice's, its VAT split. 422 already_processed, or revenue_taken when the piece already carries another invoice",
              "parameters" => [ param("revenue_id", "integer", "for a sale"), param("expense_id", "integer", "for a purchase") ]
            }
          },
          "/administratio/billit_invoices/{id}/ignore" => {
            "post" => { "summary" => "Ignore a pending invoice already in the books another way: nothing is created or changed, it leaves the queue " \
                                     "(it can be put back from the Factures Peppol screen). 422 already_processed" }
          },
          "/administratio/journal" => {
            "get" => {
              "summary" => "The hub's piece journal (append-only, hash-chained): every creation, change, receipt added/removed and deletion of an expense, " \
                           "revenue or ledger movement, newest first. `chain.intact` says whether the hash chain is unbroken",
              "parameters" => [
                param("auditable_type", "string", "Expense | Revenue | Transaction | MileageClaim | FiscalYear | VatDeclaration | VatAdjustment"), param("auditable_id", "integer"),
                param("event_action", "string", "created | updated | document_added | document_removed | deleted | closed | reopened"),
                param("from", "string", format: "date"), param("to", "string", format: "date"),
                param("limit", "integer"), param("offset", "integer")
              ]
            }
          },
          "/administratio/journal/{id}" => {
            "get" => { "summary" => "One journal line (changeset: field => [before, after]; snapshot: the whole piece when deleted)" }
          },
          "/administratio/fiscal-years" => {
            "get" => {
              "summary" => "Fiscal years of the hub's legal structures, newest first (calendar years, created on demand from the first piece to the current year), " \
                           "with revenues, expenses and result — frozen once closed",
              "parameters" => [ param("structure_id", "integer") ]
            }
          },
          "/administratio/fiscal-years/{id}" => {
            "get" => { "summary" => "One fiscal year: its bilan (totals, categories, treasury, debts and receivables, pieces), while open the pre-closing checks, " \
                                   "and `legal` — the annual accounts at the small ASBL model (revenues and expenses by legal rubric, patrimoine, annex texts)" },
            "patch" => {
              "summary" => "Update a fiscal year (hub admins). Open: the annex — evaluation rules, important rights and commitments, extra information, " \
                           "and the patrimoine items the pieces do not know (422 closed once closed). Closed: the approval by the general assembly, the discharge and the filing (422 not_closed while open)",
              "parameters" => [
                param("approved_by_assembly_id", "integer", "Closed years only: the general assembly (same structure, held after the end) that approved the accounts; null removes it"),
                param("discharge_granted", "boolean", "Closed years only"), param("filed_on", "string", "Closed years only: filing at the court registry", format: "date"),
                param("regles_evaluation", "string"), param("droits_engagements", "string"), param("informations", "string"),
                param("patrimoine", "object", "Manual items, in cents or euros (\"1.234,56\"): #{::FiscalYear::MANUAL_ASSETS.join(", ")}. " \
                                              "creances, liquidites, dettes_fournisseurs and dettes_membres are computed from the books")
              ]
            }
          },
          "/administratio/fiscal-years/{id}/accounts" => {
            "get" => { "summary" => "The annual accounts as a PDF (application/pdf): statement of revenues and expenses with the previous year, then the annex. " \
                                    "Every page says PROJET while the year is open" }
          },
          "/administratio/fiscal-years/{id}/close" => {
            "post" => { "summary" => "Close the fiscal year (hub admins): freezes the bilan and locks every piece and movement dated in it. " \
                                     "422 not_closable (with the blocking checks) or already_closed; 403 forbidden for non-admins" }
          },
          "/administratio/fiscal-years/{id}/reopen" => {
            "post" => {
              "summary" => "Reopen a closed fiscal year (hub admins). The reason and the frozen bilan stay in the journal. 422 when the reason is missing or the following year is closed",
              "parameters" => [ param("reason", "string", "Why the year is reopened", required: true) ]
            }
          },
          "/administratio/structures" => {
            "post" => {
              "summary" => "Create a legal structure of the hub (name, enterprise number, VAT regime, default, commercial identity)",
              "parameters" => structure_params
            }
          },
          "/administratio/structures/{id}" => {
            "patch" => { "summary" => "Update a legal structure (same fields as create)", "parameters" => structure_params },
            "delete" => { "summary" => "Delete a legal structure — refused (422 undeletable) while pieces or cash accounts are attached" }
          },
          # 2026-10-22 — Administratif › Catégories.
          "/administratio/categories" => {
            "get" => { "summary" => "Expense/revenue categories of the hub, in order, with how many expenses and revenues carry each label " \
                                    "(`system` = written by My Semisto itself: not renamable nor deletable), plus `unlisted` labels typed on pieces but missing from the list" },
            "post" => { "summary" => "Add a category at the end of the list, enabled",
                        "parameters" => [ param("label", "string", required: true), param("kind", "string", "expense | revenue | both (default both)") ] }
          },
          "/administratio/categories/{id}" => {
            "patch" => { "summary" => "Rename, change side or archive (enabled=false) a category. A rename moves every piece carrying the old label " \
                                      "(`moved`); pieces of a closed fiscal year keep it (`kept`). 422 for a system label",
                         "parameters" => [ param("label", "string"), param("kind", "string", "expense | revenue | both"), param("enabled", "boolean") ] },
            "delete" => { "summary" => "Delete a category. Unused: deleted. Used: `replace_with` (another category id) receives its pieces; when some " \
                                       "pieces keep the label (closed year), the category is archived instead (`result`: deleted | archived). 422 in_use without replace_with, or system label",
                          "parameters" => [ param("replace_with", "integer", "Category receiving the pieces") ] }
          },
          "/administratio/categories/{id}/move" => {
            "patch" => { "summary" => "Move a category one step up or down among the categories of the same state (active or archived)",
                         "parameters" => [ param("direction", "string", "up | down", required: true) ] }
          },
          "/administratio/categories/merge" => {
            "post" => { "summary" => "Move the pieces carrying an unlisted label (`from`) to an existing category (`into`)",
                        "parameters" => [ param("from", "string", required: true), param("into", "integer", required: true) ] }
          }
        }
      end

      def self.subsidy_record_params
        %w[revenue_ids expense_ids].map do |name|
          { "name" => "#{name}[]", "in" => "query", "schema" => { "type" => "array", "items" => { "type" => "integer" } } }
        end
      end

      def self.subsidy_params
        [
          param("structure_id", "integer"), param("funder_id", "integer", "Contact of the funding body"),
          param("funder_name", "string", "When the funder is not a contact"), param("title", "string"),
          param("reference", "string", "File number at the funder"), param("project_id", "integer"), param("pole_id", "integer"),
          param("status", "string", ::Subsidy::STATUSES.join(" | ")), param("granted_cents", "integer"),
          param("decided_on", "string", format: "date"), param("period_starts_on", "string", format: "date"),
          param("period_ends_on", "string", format: "date"), param("report_due_on", "string", "Justification deadline", format: "date"),
          param("reported_on", "string", "Justification sent on", format: "date"), param("notes", "string")
        ]
      end

      def self.budget_line_params
        [
          param("kind", "string", "revenue | expense"), param("pole_id", "integer", "Empty = common costs"),
          param("category", "string", "Category label of the pieces; empty = the rest of the pole"),
          param("amount_cents", "integer", "Amount excl. VAT"), param("notes", "string")
        ]
      end

      def self.board_mandate_params
        [
          param("structure_id", "integer"), param("member_id", "integer", "Optional: a director need not be a registered member"),
          param("full_name", "string", "Defaults to the member's name"),
          param("role", "string", ::BoardMandate::ROLES.join(" | ")),
          param("starts_on", "string", format: "date"), param("ends_on", "string", "Planned end; empty = indefinite", format: "date"),
          param("appointed_by_assembly_id", "integer", "General assembly of the same structure"),
          param("published_on", "string", "Publication in the Moniteur belge", format: "date"),
          param("ended_on", "string", "Actual end (resignation, revocation)", format: "date"), param("notes", "string")
        ]
      end

      def self.structure_params
        [
          param("name", "string"), param("enterprise_number", "string"),
          param("vat_regime", "string", "normal | franchise"), param("default", "boolean"),
          param("address", "string"), param("email", "string"), param("phone", "string"),
          param("iban", "string"), param("website", "string"), param("terms_url", "string"),
          param("ubo_confirmed_on", "string", "Last confirmation of the UBO register", format: "date")
        ]
      end

      def self.administratio_ledger
        movement = [
          param("amount_cents", "integer", "Positive magnitude (or already signed); the sign follows `direction`"),
          param("amount_euros", "string", "Alternative to amount_cents, e.g. 12,50"),
          param("direction", "string", "in (credit) | out (debit)"),
          param("date", "string", format: "date"), param("counterpart", "string"),
          param("memo", "string"), param("category", "string")
        ]
        {
          "/administratio/transactions" => {
            "get" => {
              "summary" => "The ledger table of the Mouvements screen, with `accounts` [{id, name, kind}] (the hub's cash accounts: account filter, " \
                           "cash_account_id cell, entry form). Paginated by default (limit, offset); `all=true` returns the whole filter up to `cap` " \
                           "(5000) and says `capped` beyond. Also returns counts_by_tab (to_reconcile, reconciled, ignored, cash) on the filter before the tab, " \
                           "count_all, totals {count, credit_cents, debit_cents} on the whole filter and category_labels. Each row carries what draws it with no " \
                           "per-row call: direction, source_kind (bank | cash | manual), cash_account {id, name, kind}, reconciled_document {type, id, name, url}, " \
                           "frozen (bank | cash_piece | reconciled | null), fiscal_locked, edit_fields (the cells the field call accepts on it) and deletable",
              "parameters" => [
                param("tab", "string", "to_reconcile | reconciled | ignored | cash (the v1 tabs)"),
                param("year", "integer", "Calendar year of the movements"),
                param("status", "string"), param("cash_account_id", "integer"), param("q", "string", "Counterpart, memo or category"),
                param("from", "string", format: "date"), param("to", "string", format: "date"),
                param("all", "boolean", "Whole filter, no pagination, up to cap"),
                param("limit", "integer"), param("offset", "integer")
              ]
            },
            "post" => {
              "summary" => "Record a manual ledger movement (cash_account_id of the hub, else the cash box when absent). 404 when cash_account_id is not a cash account of the hub (never a silent fallback). 422 fiscal_year_closed when dated in a closed fiscal year",
              "parameters" => movement + [ param("cash_account_id", "integer") ]
            }
          },
          "/administratio/transactions/{id}" => {
            "get" => { "summary" => "One ledger row, same shape as a row of the list (frozen, fiscal_locked, edit_fields, deletable, reconciled_document…)" },
            "patch" => {
              "summary" => "Correct a ledger movement, as the v1 drawer: a movement from a bank statement, generated by a cash piece, or reconciled with a " \
                           "piece keeps its date, direction, amount and cash account (422 movement_frozen with reason bank | cash_piece | reconciled and " \
                           "the fields refused; nothing is written; undo the reconciliation first). An amount_cents or amount_euros sent without " \
                           "direction keeps the movement's existing direction (a negative amount_cents means out). cash_account_id is resolved in the " \
                           "hub (404 otherwise). 422 fiscal_year_closed when it is, or would move, in a closed fiscal year",
              "parameters" => movement + [ param("cash_account_id", "integer") ]
            },
            "delete" => {
              "summary" => "Delete a manual ledger movement: 422 fiscal_year_closed when dated in a closed fiscal year, 422 undeletable while reconciled or when generated by a cash piece; the movement and the reason stay in the journal",
              "parameters" => [ param("reason", "string", "Deletion reason (required for a manual movement)") ]
            }
          },
          "/administratio/transactions/{id}/field" => {
            "patch" => {
              "summary" => "Edit ONE cell of the ledger table (v1 inline edit) and return the row. field: date | cash_account_id | counterpart | memo | category | " \
                           "credit | debit (credit/debit set the amount and its direction). 422 field_not_editable outside that list, 422 movement_frozen " \
                           "(reason, fields) for date, cash_account_id, credit or debit of a bank, cash-piece or reconciled movement, 422 invalid for a bad amount or date, " \
                           "422 fiscal_year_closed in a closed fiscal year",
              "parameters" => [ param("field", "string", required: true), param("value", "string") ]
            }
          },
          "/administratio/transactions/{id}/reconcile_km" => {
            "post" => {
              "summary" => "Pay an APPROVED mileage claim of the hub (its expense is generated or settled at the movement date) and reconcile this movement with it",
              "parameters" => [ param("claim_id", "integer", required: true) ]
            }
          },
          "/administratio/transactions/{id}/proposals" => {
            "get" => {
              "summary" => "Scored reconciliation proposals for this movement, as the Rapprochement screen shows them: exact-amount expenses/revenues, approved mileage claims, pending payments, registrations whose balance due covers the amount and whose person is named in the counterparty or memo (kind inscription), plus open pieces of a close amount linked by counterparty or reference. Each has level (sur | probable | faible), score, reasons, warnings, days_apart, amount_gap_cents, obvious (what Enter would reconcile) and the action to call"
            }
          },
          "/administratio/transactions/{id}/reconcile_registration" => {
            "post" => {
              "summary" => "Cash in a pending payment of the hub (Academy registration or membership fee): creates the revenue, marks the payment paid, reconciles this movement. With participant_id instead (a registration with a balance due, proposal kind `inscription`), a payment of the movement's amount is created first (422 when the amount exceeds what is due)",
              "parameters" => [ param("payment_id", "integer", "Pending payment to cash in (or send participant_id)"),
                                param("participant_id", "integer", "Registration whose balance due covers the movement (or send payment_id)") ]
            }
          },
          "/administratio/transactions/{id}/reconcile_registrations" => {
            "post" => {
              "summary" => "Share ONE incoming movement among several registrations of ONE Academy activity: each gets a paid payment of its share " \
                           "(its payment plan follows), one revenue of the movement's amount is created and reconciled. The shares must add up to the " \
                           "movement and none may exceed what the registration still owes: 422 invalid otherwise, nothing is written",
              "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
                "type" => "object", "required" => %w[registrations],
                "properties" => { "registrations" => { "type" => "array", "items" => {
                  "type" => "object", "required" => %w[participant_id amount_cents],
                  "properties" => { "participant_id" => { "type" => "integer" }, "amount_cents" => { "type" => "integer" } }
                } } }
              } } } }
            }
          }
        }
      end

      # A6 : l'écran Rapprochement (#1580) et les codes nommés de ses gestes.
      def self.administratio_reconciliation
        refusal = "422 cash_piece_movement (generated by a cash piece, already settled), 422 movement_reconciled (undo first), " \
                "422 direction_mismatch (an expense is paid by an outgoing movement, a revenue cashed by an incoming one, the reverse for " \
                "a negative piece; a VAT balance to pay goes out, a refund comes in; a mileage claim goes out, a payment comes in), " \
                "422 fiscal_year_closed / fiscal_year_closed_payment when the piece would be paid in a closed fiscal year"
        {
          "/administratio/reconciliation" => {
            "get" => {
              "summary" => "The Rapprochement screen: counts {to_process, ignored, reconciled}, total_open_cents, months (YYYY-MM), accounts [{id, name, kind}] and the page " \
                           "of the chosen view. to_process: the queue scored in ONE pass by the screen's engine, obvious ones first, each " \
                           "movement with ready, hint {level: sur | piste | faible | aucune, leads}, create_document (expense | revenue) and " \
                           "its propositions (kind, id, title, date, days_apart, counterparty, reference, status, amount_cents, " \
                           "amount_gap_cents, level, score, reasons, warnings, obvious, url, action): no per-row call. ignored and " \
                           "reconciled: 50 per page, reconciled with reconciled_document {type, id, name, url}. Every row has " \
                           "cash_account {id, name, kind} and fiscal_locked",
              "parameters" => [
                param("view", "string", "to_process (default) | ignored | reconciled"),
                param("year", "integer", "Calendar year of the movements (the screen's bar); absent: all dates"),
                param("account_id", "integer"), param("direction", "string", "in | out"),
                param("month", "string", "YYYY-MM, one of `months`"), param("q", "string", "Counterpart or communication"),
                param("page", "integer")
              ]
            }
          },
          "/administratio/reconciliation/registrations" => {
            "get" => {
              "summary" => "Academy activities with a balance to collect and their registrations (due_cents, companions whose seat the balance covers), " \
                           "to share one incoming movement among several registrations. People named in the counterparty or memo come first (named). " \
                           "Empty for an outgoing movement",
              "parameters" => [ param("transaction_id", "integer", required: true) ]
            }
          },
          "/administratio/reconciliation/search" => {
            "get" => {
              "summary" => "Search another piece for a movement (open expenses and revenues, any amount, by name, counterparty or reference), " \
                           "as the screen's search: each result has amount_gap_cents, settled, url and the reconcile action. Negative pieces " \
                           "(credit notes) are left out: they expect the other direction",
              "parameters" => [ param("transaction_id", "integer", required: true), param("q", "string") ]
            }
          },
          "/administratio/transactions/{id}/reconcile" => {
            "post" => {
              "summary" => "Reconcile with a document (document_type: Expense|Revenue|VatDeclaration, document_id): marks the piece paid or received at " \
                           "the movement date; a VAT filing gets it as its payment date. 422 document_not_found (not in the hub), " \
                           "422 document_already_reconciled with transaction_id (pass partial: true for a payment in instalments), #{refusal}",
              "parameters" => [ param("document_type", "string", required: true), param("document_id", "integer", required: true),
                                param("partial", "boolean", "One piece settled by several movements") ]
            },
            "delete" => { "summary" => "Undo the reconciliation. When no other movement settles the piece and its payment is this movement's " \
                                       "(same date), the piece goes back: expense ready_for_payment without payment_date, revenue confirmed " \
                                       "without received_at, VAT declaration paid_on null. A piece born of a mileage-claim payment or of a registration or " \
                                       "membership cash-in stays as it is (the claim or payment stays paid): only the movement goes back to the queue. " \
                                       "422 movement_not_reconciled; 422 fiscal_year_closed " \
                                       "when that payment is dated in a closed fiscal year (nothing changes)" }
          },
          "/administratio/transactions/{id}/ignore" => {
            "post" => { "summary" => "Set aside a movement with no piece (bank fees, internal transfer). 422 cash_piece_movement, 422 movement_reconciled" }
          },
          "/administratio/transactions/{id}/restore" => {
            "post" => { "summary" => "Put an ignored movement back in the queue. 422 movement_not_ignored" }
          }
        }
      end

      def self.administratio_mileage
        {
          "/administratio/mileage_claims/{id}" => {
            "patch" => {
              "summary" => "Edit a mileage claim — hub admin, or its author while submitted (403 not_editable). Only the keys sent are written; the amount is recomputed (kilometers × rate). Kilometers and rate are frozen once an expense is linked (422)",
              "parameters" => [
                param("kilometers", "number", "95.5 or « 95,5 », « 1 234,5 »: one decimal at most; anything else is refused (422 invalid), never rounded"),
                param("rate_cents", "integer", "Rate per km, in cents"),
                param("rate_euros", "string", "Rate per km in euros (« 0,42 »), when rate_cents is not sent: two decimals at most, refused otherwise"),
                param("period", "string"), param("journey", "string", "Journey / purpose, plain text"),
                param("external_requester_name", "string", "Only for a claim without a user account"),
                param("external_requester_email", "string", "Only for a claim without a user account")
              ]
            },
            "delete" => {
              "summary" => "Delete a mileage claim — its author while still submitted, or a hub admin when no expense is linked (403/422 undeletable otherwise). The whole claim and the reason stay in the journal",
              "parameters" => [ param("reason", "string", "Deletion reason — required unless the author withdraws a submitted claim") ]
            }
          },
          "/administratio/mileage_claims/{id}/approve" => {
            "post" => { "summary" => "Approve a submitted mileage claim — hub admin, not one's own claim unless the hub has a single admin (403 not_decidable). The token bearer is recorded as decider" }
          },
          "/administratio/mileage_claims/{id}/reject" => {
            "post" => {
              "summary" => "Reject a submitted mileage claim (same guard as approve), with an optional reason",
              "parameters" => [ param("decision_reason", "string") ]
            }
          },
          "/administratio/mileage_claims/{id}/mark_paid" => {
            "post" => {
              "summary" => "Mark an APPROVED mileage claim paid (hub admin): generates or settles its reimbursement expense (422 not_payable otherwise). " \
                           "The expense is a piece: 422 fiscal_year_closed when it would be written or paid in a closed fiscal year; the claim stays approved",
              "parameters" => [ param("paid_on", "string", "Defaults to today", format: "date") ]
            }
          },
          "/administratio/mileage_claims/{id}/field" => {
            "patch" => {
              "summary" => "Edit ONE cell of the Administratif table: field is #{::Administratio::MileageClaimsController::INLINE_FIELDS.join(' | ')} " \
                           "(422 field_not_editable otherwise). Same guards as the cell: 403 not_editable (hub admin, or the author while submitted), " \
                           "422 amount_locked (kilometers once an expense is linked), 422 journey_multiline (a multi-line journey is edited with PATCH " \
                           "/administratio/mileage_claims/{id}). Kilometers read « 95,5 » or 95.5; the amount is recomputed. 422 invalid {field, value, " \
                           "messages}. Returns the claim as GET /administratio/mileage_claims/{id}.",
              "parameters" => [ param("field", "string", required: true), param("value", "string") ]
            }
          }
        }
      end

      def self.administratio_members
        {
          "/administratio/members" => {
            "post" => {
              "summary" => "Add a member manually: name + email → global Member (found or created) + enrollment in the hub",
              "parameters" => [
                param("email", "string", required: true), param("name", "string"),
                param("membership_type", "string", "adherent (default) | effectif"),
                param("joined_on", "string", "Defaults to today", format: "date")
              ]
            }
          },
          "/administratio/members/{id}/update_registry" => {
            "patch" => {
              "summary" => "Register of members (CSA art. 9:3): the member's domicile and the dated exit decision of an enrollment ({id})",
              "parameters" => [
                param("address", "string", "Domicile of the member (multi-line)"),
                param("left_on", "string", "Exit date; empty = still a member", format: "date"),
                param("leave_reason", "string", "demission | reputee_demission | exclusion | deces — required with left_on")
              ]
            }
          },
          "/administratio/mandates" => {
            "get" => {
              "summary" => "Board mandates of the hub's structures (president, treasurer, directors…), with their alerts: to_publish (not published in the Moniteur belge a month after appointment), expired, expiring (within 90 days). member_id and notes go to hub admins only (null otherwise)",
              "parameters" => [ param("structure_id", "integer"), param("current", "boolean", "Only the mandates in force today") ]
            },
            "post" => { "summary" => "Record a board mandate (hub admins)", "parameters" => board_mandate_params }
          },
          "/administratio/mandates/{id}" => {
            "patch" => { "summary" => "Update a board mandate — set ended_on to close it (resignation, early end); hub admins", "parameters" => board_mandate_params },
            "delete" => { "summary" => "Delete a board mandate entered by mistake (hub admins). A mandate that ends keeps its trace: set ended_on instead" }
          },
          "/administratio/budgets" => {
            "get" => {
              "summary" => "Annual budgets of the hub's structures (priority 6 of the accounting audit): one per structure and year, " \
                           "status draft | approved (frozen once a general assembly approved it), totals excl. VAT",
              "parameters" => [ param("structure_id", "integer"), param("year", "integer") ]
            },
            "post" => {
              "summary" => "Create the budget of a year for a structure, empty or prefilled (`prefill=true`) from the previous year's " \
                           "actuals, line by line (pole x category, rounded to the euro). 422 already_exists with `budget_id`",
              "parameters" => [ param("structure_id", "integer", "Defaults to the hub's default structure"),
                                param("year", "integer", required: true), param("prefill", "boolean"), param("notes", "string") ]
            }
          },
          "/administratio/budgets/{id}" => {
            "get" => { "summary" => "A budget with its comparison to actuals: `comparison.rows` (one per budget line, plus " \
                                    "`unbudgeted` rows for actuals no line takes), budget_cents, actual_cents, variance_cents, ratio, " \
                                    "`unfavorable` (expense above or revenue below budget), totals and `year_elapsed`. Actuals are " \
                                    "realised pieces excl. VAT; a line without category takes the rest of its pole" },
            "patch" => { "summary" => "Update the budget's notes", "parameters" => [ param("notes", "string") ] },
            "delete" => { "summary" => "Delete a draft budget (422 budget_approved once approved)" }
          },
          "/administratio/budgets/{id}/prefill" => {
            "post" => { "summary" => "Replace the lines of a draft budget by the previous year's actuals" }
          },
          "/administratio/budgets/{id}/approve" => {
            "post" => { "summary" => "Record the general assembly (same structure) that approved the budget; the budget freezes (hub admins)",
                        "parameters" => [ param("approved_by_assembly_id", "integer", required: true) ] }
          },
          "/administratio/budgets/{id}/withdraw_approval" => {
            "post" => { "summary" => "Withdraw the approval: the budget becomes an editable draft again (hub admins)" }
          },
          "/administratio/budgets/{budget_id}/lines" => {
            "post" => { "summary" => "Add a line to a draft budget", "parameters" => budget_line_params }
          },
          "/administratio/budget_lines" => {
            "get" => { "summary" => "The lines of a budget, without actuals (GET /administratio/budgets/{id} gives them with the comparison)",
                       "parameters" => [ param("budget_id", "integer", required: true) ] }
          },
          "/administratio/budget_lines/{id}" => {
            "patch" => { "summary" => "Update a line of a draft budget (422 if the budget is approved)", "parameters" => budget_line_params },
            "delete" => { "summary" => "Remove a line of a draft budget" }
          },
          "/administratio/subsidies" => {
            "get" => { "summary" => "Subsidies of the hub's structures (priority 6): granted amount, tranches received (linked revenues), " \
                                    "amount to receive, justified expenses (linked expenses, excl. VAT), justification deadline (`report_state`: done | late | soon | later)",
                       "parameters" => [ param("structure_id", "integer"), param("status", "string", ::Subsidy::STATUSES.join(" | ")) ] },
            "post" => { "summary" => "Record a subsidy decision", "parameters" => subsidy_params }
          },
          "/administratio/subsidies/{id}" => {
            "get" => { "summary" => "A subsidy with its figures and linked pieces" },
            "patch" => { "summary" => "Update a subsidy (e.g. set reported_on once the justification is sent)", "parameters" => subsidy_params },
            "delete" => { "summary" => "Delete a subsidy; its linked pieces stay, unlinked" }
          },
          "/administratio/volunteers" => {
            "get" => { "summary" => "Annual nominative list of volunteer reimbursements (priority 8): the legal scale of the year " \
                                    "(car ceiling per km, flat-rate allowance per day/year, 2 000 km cumulation rule), one row per person " \
                                    "with their approved or paid mileage claims, and the checks (rate above the legal ceiling, more than 2 000 km). " \
                                    "A member sees only their own row",
                       "parameters" => [ param("year", "integer"), param("structure_id", "integer") ] }
          },
          "/administratio/volunteer_allowances" => {
            "get" => { "summary" => "Volunteer flat-rate allowances (priority 8). A member reads only their own",
                       "parameters" => [ param("year", "integer"), param("user_id", "integer") ] },
            "post" => { "summary" => "Record a flat-rate allowance (hub admins). Refused (422) beyond the legal scale: daily cap × days, " \
                                     "yearly cap (raised one for special categories), or when the person already has more than 2 000 km " \
                                     "of real travel costs that year. Creates its expense, ready for payment",
                        "parameters" => [ param("user_id", "integer", "A hub member; or volunteer_name"), param("volunteer_name", "string"),
                                          param("volunteer_email", "string"), param("on", "string", required: true, format: "date"),
                                          param("days", "integer"), param("amount_cents", "integer", required: true),
                                          param("special_category", "boolean"), param("purpose", "string"), param("structure_id", "integer") ] }
          },
          "/administratio/volunteer_allowances/{id}" => {
            "get" => { "summary" => "A flat-rate allowance" },
            "delete" => { "summary" => "Withdraw an allowance and its expense, while the expense is neither paid nor reconciled (hub admins)" }
          },
          "/administratio/coda_imports" => {
            "get" => { "summary" => "CODA bank statement imports (priority 7): account, statement period and balances, counts " \
                                    "(created, adopted = matched to a manually entered movement, skipped = already imported, ignored = Stripe payouts) " \
                                    "and the balance check (ledger vs bank at the new balance date)",
                       "parameters" => [ param("cash_account_id", "integer") ] },
            "post" => { "summary" => "Import a CODA statement (Febelfin v2) into a bank account's ledger, without duplicates. " \
                                     "Send the file as multipart `file` or its text as `content`; `dry_run=true` returns the preview " \
                                     "(movement by movement) without writing. Refused (422 coda_refused) if the file is unreadable, " \
                                     "unbalanced or belongs to another account (IBAN)",
                        "parameters" => [ param("cash_account_id", "integer", required: true), param("content", "string", "The statement text"),
                                          param("filename", "string"), param("dry_run", "boolean") ] }
          },
          "/administratio/coda_imports/{id}" => {
            "get" => { "summary" => "A CODA import with the ids of the movements it created and adopted" },
            "delete" => { "summary" => "Undo the import: created movements are deleted (journaled with a reason), adopted ones lose their bank fingerprint. " \
                                       "Refused while a created movement is reconciled" }
          },
          "/administratio/subsidies/{id}/link" => {
            "post" => { "summary" => "Link revenues (tranches) and/or expenses (justified) of the same structure to the subsidy",
                        "parameters" => subsidy_record_params }
          },
          "/administratio/subsidies/{id}/unlink" => {
            "post" => { "summary" => "Unlink revenues and/or expenses from the subsidy (the pieces stay)",
                        "parameters" => subsidy_record_params }
          },
          "/administratio/governance/registry" => {
            "get" => {
              "summary" => "The register of members of a structure as a PDF (effective members, domicile, admission date, dated exit decision)",
              "parameters" => [ param("structure_id", "integer", "Defaults to the hub's default structure") ]
            }
          },
          "/administratio/vat" => {
            "get" => {
              "summary" => "The VAT return of a quarter for a structure, as the TVA screen computes it: every grid of the Belgian periodic return in cents (00/01/02/03/44/49 outputs, 54/55/56/59/63/64 taxes, 81/82/85/86/87/88 inputs, 71/72 balance), out-of-scope revenues (membership fees, donations, subsidies), open checks, due date (25th of the following month) and the recorded filing with what changed since (`drift`: grid => [filed, now])",
              "parameters" => [ param("quarter", "string", "e.g. 2026-T3; defaults to the last completed quarter"),
                                param("structure_id", "integer", "Defaults to the hub's default structure") ]
            }
          },
          "/administratio/vat/intervat" => {
            "get" => {
              "summary" => "The quarter's return as an Intervat XML file (VATConsignment schema), to upload in Intervat (« Charger un fichier »). 422 not_ready with `missing` (franchise, vat_number, address)",
              "parameters" => [ param("quarter", "string", "e.g. 2026-T3"), param("structure_id", "integer"),
                                param("refund", "string", "1 = ask the refund of a credit"),
                                param("payment", "string", "1 = ask for payment forms") ]
            }
          },
          "/administratio/vat/listing" => {
            "get" => {
              "summary" => "The annual client listing of a structure (due March 31 of the next year): Belgian VAT-registered customers " \
                           "with at least 250 € excl. VAT of 6/12/21 % revenues in the year (`clients`: vat_number, name, contact_id, " \
                           "turnover_cents, vat_cents, revenue_ids), totals, `nihil` (no client: nothing to file, Q4 return says so), " \
                           "`missing` (taxed revenues of an organisation without a Belgian VAT number, or a Billit invoice without client), " \
                           "`below_threshold`, and what blocks the XML file (`blockers`)",
              "parameters" => [ param("year", "integer", "Defaults to last calendar year"), param("structure_id", "integer") ]
            }
          },
          "/administratio/vat/listing/xml" => {
            "get" => {
              "summary" => "The annual client listing as an Intervat XML file (ClientListingConsignment schema). 422 not_ready with " \
                           "`blockers` (franchise, vat_number, address, nihil)",
              "parameters" => [ param("year", "integer"), param("structure_id", "integer") ]
            }
          },
          "/administratio/vat-declarations" => {
            "get" => {
              "summary" => "Recorded VAT filings, newest first: filing date, the grids as filed (frozen), balance, payment date",
              "parameters" => [ param("structure_id", "integer") ]
            },
            "post" => {
              "summary" => "Record that a quarter's return was filed on Intervat (hub admins): today's grids are frozen with it — or, for a filing made before/outside My Semisto, the `grids` as actually filed (the balance follows from 71/72). 422 when the quarter already has a filing, the structure is under the franchise, or `grids` holds a non-integer (invalid_grids)",
              "parameters" => [ param("quarter", "string", "e.g. 2026-T3", required: true), param("structure_id", "integer"),
                                param("filed_on", "string", "Defaults to today", format: "date"),
                                param("restitution", "boolean", "Refund of a credit was asked"), param("notes", "string"),
                                param("grids", "object", "Grids as filed on Intervat, in cents ({\"03\": 1345489, …, \"71\": 35617}); omit to freeze today's computation") ]
            }
          },
          "/administratio/vat-adjustments" => {
            "get" => {
              "summary" => "VAT adjustments (grids 61/62) recorded for a quarter's return: a past filing that changed after it was filed is corrected in a later return",
              "parameters" => [ param("structure_id", "integer"), param("quarter", "string", "e.g. 2026-T3") ]
            },
            "post" => {
              "summary" => "Record an adjustment in a quarter's return (hub admins): grid 61 (in favour of the State) or 62 (in favour of the declarant), amount in cents, reason. It enters the grids, the balance and the Intervat file. A structure_id outside the hub is 404 (without one, the default structure); a quarter covered by a closed fiscal year of the structure is 422 fiscal_year_closed",
              "parameters" => [ param("quarter", "string", "e.g. 2026-T3", required: true), param("structure_id", "integer"),
                                param("grid", "string", "61 | 62", required: true), param("amount_cents", "integer", "Positive", required: true),
                                param("reason", "string", nil, required: true) ]
            }
          },
          "/administratio/vat-adjustments/{id}" => {
            "delete" => { "summary" => "Remove an adjustment (hub admins); the piece journal keeps its trace. 422 fiscal_year_closed when its quarter is covered by a closed fiscal year" }
          },
          "/administratio/vat-declarations/{id}" => {
            "patch" => { "summary" => "Record the payment date or notes of a filing (hub admins)",
                         "parameters" => [ param("paid_on", "string", nil, format: "date"), param("notes", "string") ] },
            "delete" => { "summary" => "Remove a filing recorded by mistake (hub admins); the piece journal keeps its trace" }
          },
          "/administratio/members/{id}/change_type" => {
            "patch" => {
              "summary" => "Change the membership type of an enrollment ({id}), journaled at its effective date",
              "parameters" => [
                param("membership_type", "string", "adherent | effectif", required: true),
                param("effective_on", "string", "Defaults to today", format: "date")
              ]
            }
          },
          "/administratio/members/{id}/create_user_account" => {
            "post" => { "summary" => "Create the Terranova user account of an enrollment's member (member role in the hub) and email a sign-in link — silent during the quiet period (`email_sent`). 422 already_user" }
          },
          "/administratio/members/{id}/mark_fee_paid" => {
            "patch" => {
              "summary" => "Mark the oldest pending membership fee of an enrollment paid (bank transfer, source paid_manual) — sends the confirmation email. 422 no_pending_fee",
              "parameters" => [ param("paid_on", "string", "Defaults to today", format: "date") ]
            }
          },
          "/administratio/members/{id}/send_fee_reminder" => {
            "post" => { "summary" => "Email ONE member a reminder for the oldest pending membership fee (same payment link; creates it if missing) and stamp `reminded_at`. 422 no_reminder (no pending fee, zero amount or no email)" }
          },
          "/administratio/members/promote_contacts" => {
            "post" => {
              "summary" => "Promote hub contacts (email required, not yet members) to adherent members with an offered fee; optional welcome email. Hub admins only (403 forbidden). 422 none_promoted",
              "parameters" => [
                { "name" => "contact_ids[]", "in" => "query", "required" => true,
                  "schema" => { "type" => "array", "items" => { "type" => "integer" } } },
                param("send_welcome", "boolean", "Send the welcome email (default false)")
              ]
            }
          },
          "/administratio/members/fee_campaign" => {
            "post" => { "summary" => "BULK EMAIL: membership fee campaign 2026: for every member not in good standing until Dec 31, opens a pending fee + payment link and emails it. Hub admins only (403 forbidden). Idempotent; returns `sent`. Closed once 2026 is over: sends nothing, `sent` is 0" }
          },
          "/administratio/members/conversion_value_emails" => {
            "post" => { "summary" => "BULK EMAIL: offered-membership conversion, send #1: the value email (no amount). Hub admins only (403 forbidden). Each enrollment receives it once; returns `sent`" }
          },
          "/administratio/members/conversion_invitations" => {
            "post" => { "summary" => "BULK EMAIL: offered-membership conversion, send #2: voluntary invitation with payment link, 7+ days after the value email. Hub admins only (403 forbidden). Idempotent; returns `sent`" }
          },
          "/administratio/membership_fee_rates" => {
            "post" => {
              "summary" => "Add a membership fee rate period (read them at GET /asbl/rates or /my/administration/members/fee-scale). Hub admins only (403 forbidden). " \
                           "422 invalid_amount when amount_cents is not an integer or amount_euros cannot be read (never stored as 0)",
              "parameters" => [
                param("membership_type", "string", "adherent | effectif", required: true),
                param("amount_cents", "integer"), param("amount_euros", "string", "Alternative to amount_cents, as typed: 20 or 20,50"),
                param("valid_from", "string", format: "date", required: true),
                param("valid_until", "string", format: "date"), param("structure_id", "integer")
              ]
            }
          },
          "/administratio/membership_fee_rates/{id}" => {
            "delete" => { "summary" => "Delete a fee rate period: refused (422 undeletable) once the period has started. Hub admins only (403 forbidden)" }
          },
          "/administratio/general_assemblies" => {
            "post" => { "summary" => "Create a general assembly (read them at GET /my/administration/assemblies or /asbl/assemblies)", "parameters" => assembly_params }
          },
          "/administratio/general_assemblies/{id}" => {
            "patch" => { "summary" => "Update a general assembly", "parameters" => assembly_params },
            "delete" => { "summary" => "Delete a general assembly : refused (422 undeletable) while it carries the approval of accounts" }
          },
          "/administratio/general_assemblies/{id}/documents/{document_id}" => {
            "delete" => {
              "summary" => "Remove ONE document from a general assembly (the assembly stays)",
              "parameters" => [ param("document_id", "integer", location: "path", required: true) ]
            }
          },
          "/administratio/full-member-requests/{id}/accept" => {
            "patch" => {
              "summary" => "Accept a pending « become effectif » request: the enrollment becomes effectif at effective_on (journaled). Hub admins only (403 forbidden); " \
                           "422 invalid when effective_on is not an ISO date (YYYY-MM-DD); 404 for a request of another hub",
              "parameters" => [ param("effective_on", "string", "Defaults to today (on screen: the date of the GA)", format: "date") ]
            }
          },
          "/administratio/full-member-requests/{id}/decline" => {
            "patch" => { "summary" => "Decline a pending « become effectif » request. Hub admins only (403 forbidden); 404 for a request of another hub" }
          }
        }
      end

      def self.assembly_params
        [ param("held_on", "string", format: "date"), param("title", "string"),
          param("notes", "string"), param("structure_id", "integer"),
          param("documents", "string", "Files to ADD (multipart documents[] or signed_id strings from POST /direct_uploads); existing ones stay") ]
      end

      def self.administratio_counter
        product = [
          param("name", "string"), param("sku", "string"), param("description", "string"),
          param("price_cents", "integer", "Price incl. VAT"), param("price_euros", "string", "Alternative to price_cents"),
          param("vat_rate", "string", "One of the hub's configured rates"),
          param("stock_quantity", "integer"), param("stock_kind", "string", "owned | consignment"),
          param("active", "boolean")
        ]
        {
          "/administratio/products" => {
            "get" => { "summary" => "List the counter products of the current hub" },
            "post" => { "summary" => "Create a counter product", "parameters" => product }
          },
          "/administratio/products/{id}" => {
            "patch" => { "summary" => "Update a counter product", "parameters" => product },
            "delete" => { "summary" => "Delete a counter product — 422 blocked once it has been sold" }
          },
          "/administratio/sales" => {
            "get" => { "summary" => "List the counter sales of the current hub (100 per page, offset)" },
            "post" => {
              "summary" => "Record a counter sale: items_attributes[] = {shop_product_id, quantity}; generates the revenue(s), decrements stock, posts the cash movement when paid cash",
              "parameters" => [
                param("sold_at", "string", format: "date", required: true),
                param("payment_method", "string", "cash | bank_transfer | bank_card | other"),
                param("customer_label", "string", "Buyer as free text (anonymous counter sale)"),
                param("contact_id", "integer", "Buyer as a contact of the hub (instead of customer_label); copied onto the revenue"),
                param("note", "string"),
                { "name" => "items_attributes[]", "in" => "query", "required" => true,
                  "schema" => { "type" => "array", "items" => { "type" => "object", "properties" => {
                    "shop_product_id" => { "type" => "integer" }, "quantity" => { "type" => "integer" }
                  } } } }
              ]
            }
          },
          "/administratio/sales/{id}" => {
            "get" => { "summary" => "One counter sale: its items (with id), buyer, total and the ids of its generated revenues" },
            "patch" => {
              "summary" => "Correct a counter sale: items (label, unit price incl. VAT, quantity, VAT rate, new or removed lines), date, payment method, buyer. " \
                           "Its revenues are updated in place (same piece number, journaled), stock moves by the difference, the cash movement follows. " \
                           "422 when the fiscal year is closed, or when a reconciled revenue would change amount, rate or payment method",
              "parameters" => [
                param("sold_at", "string", format: "date"),
                param("payment_method", "string", "cash | bank_transfer | bank_card | other"),
                param("customer_label", "string"), param("contact_id", "integer"), param("note", "string"),
                { "name" => "items_attributes[]", "in" => "query",
                  "schema" => { "type" => "array", "items" => { "type" => "object", "properties" => {
                    "id" => { "type" => "integer", "description" => "Existing line; omit for a new line" },
                    "shop_product_id" => { "type" => "integer" }, "product_name" => { "type" => "string" },
                    "unit_price_cents" => { "type" => "integer", "description" => "Unit price incl. VAT" },
                    "quantity" => { "type" => "integer" }, "vat_rate" => { "type" => "string" },
                    "_destroy" => { "type" => "boolean" }
                  } } } }
              ]
            },
            "delete" => { "summary" => "Cancel a counter sale: its revenues are deleted with a reason (journaled), stock restored. 422 when the fiscal year is closed or a revenue is reconciled" }
          }
        }
      end

      def self.financio_and_adminland
        {
          "/financio/planned_expenses" => {
            "post" => {
              "summary" => "Report a planned expense (scope financio): amount incl. VAT, stored at rate 0; enters the projected treasury",
              "parameters" => [
                param("name", "string", required: true),
                param("amount_excl_vat_euros", "string", "Amount incl. VAT, in euros (as the form)"),
                param("amount_excl_vat_cents", "integer", "Alternative, in cents"),
                param("payment_date", "string", format: "date"), param("category", "string"),
                param("structure_id", "integer", "Defaults to the hub's default structure"),
                param("pole_id", "integer")
              ]
            }
          },
          "/financio/planned_expenses/{id}" => {
            "delete" => { "summary" => "Withdraw one's own planned expense while still planned (404 otherwise)" }
          },
          "/adminland/people_merges" => {
            "get" => {
              "summary" => "Find the human accounts of the CURRENT hub to merge (hub admin, scope projecto; v2 /app/hub/settings/people-merges, v1 /adminland/people_merges/new): " \
                           "people_merges {query, results [{id, name, display_name, email, hubs [{id, name}] (the current hub only), hors_portee (the account is " \
                           "also in another hub: only a superadmin merges it)}], truncated, results_max (50)}. q matches first name, last name or e-mail; " \
                           "ids (1,2) re-reads precise accounts (the v1 survivor_id / absorbed_id prefill). Never a person of another hub.",
              "parameters" => [
                param("q", "string", "Name or e-mail fragment"),
                param("ids", "string", "Comma-separated user ids (at most two), re-read as is")
              ]
            },
            "post" => {
              "summary" => "Merge two duplicate human accounts of the hub (hub admin; superadmin when one account belongs to another hub). DEFINITIVE: dry_run=true returns the counts only " \
                           "({preview, survivor, absorbed with alias_email}); the real merge answers {survivor_id, absorbed_id, merged, message}. 403 needs_superadmin {message}, " \
                           "403 impersonation_refused during an impersonation, 422 same_person or merge_refused {messages}; 404 for a person outside the hub.",
              "parameters" => [
                param("survivor_id", "integer", "The account that stays", required: true),
                param("absorbed_id", "integer", "The account merged into the survivor", required: true),
                param("dry_run", "boolean", "Return the preview counts without merging")
              ]
            }
          }
        }
      end

      # 2026-10-29 — l'échéancier administratif d'une structure, par exercice.
      def self.administratio_deadlines
        keys = ::AdministrativeCalendar::KEYS + [ ::AdministrativeDeadline::CUSTOM ]
        writable = [
          param("key", "string", keys.join(" | ")),
          param("year", "integer", "Fiscal year (its starting year); 0 = every year (with status not_applicable: the obligation never concerns the structure)"),
          param("period", "string", "Occurrence within the year: T1..T4 for vat_return, subsidy-{id} for subsidy_report, empty otherwise"),
          param("status", "string", ::AdministrativeDeadline::STATUSES.join(" | ") + " (todo only for custom deadlines)"),
          param("done_on", "string", "Defaults to today when status is done", format: "date"),
          param("notes", "string"),
          param("title", "string", "Custom deadlines only"),
          param("due_on", "string", "Custom deadlines only", format: "date")
        ]
        {
          "/administratio/deadlines" => {
            "get" => {
              "summary" => "The administrative deadlines of a structure for a fiscal year, by due date: VAT returns (T1..T4, VAT-liable " \
                           "structures only), client listing, patrimony tax, closing the accounts, ordinary general assembly, next budget vote, " \
                           "filing the annual accounts, legal entities tax, UBO confirmation, board changes publication, subsidy reports, plus " \
                           "custom deadlines. `state`: done | late | soon (30 days) | todo | not_applicable; `source`: data (derived from records: " \
                           "VAT filing, AG approval, filing date, UBO date, mandate publication, subsidy report) | manual (set by someone, see deadline_id)",
              "parameters" => [ param("structure_id", "integer", "Defaults to the hub's default structure"),
                                param("year", "integer", "Defaults to the current year") ]
            },
            "post" => {
              "summary" => "Set the state of a catalogue obligation (done / not_applicable, updated if already set) or add a custom deadline " \
                           "(key=custom, title, due_on). 422 on an unknown key",
              "parameters" => [ param("structure_id", "integer", nil, required: true) ] + writable
            }
          },
          "/administratio/deadlines/{id}" => {
            "patch" => { "summary" => "Change a recorded state (status, done_on, notes; title and due_on of a custom deadline)", "parameters" => writable },
            "delete" => { "summary" => "Remove a recorded state: the obligation goes back to what the records say; a custom deadline disappears" }
          }
        }
      end

      private_class_method :param, :structure_params, :assembly_params, :administratio_deadlines,
                           :administratio_records, :administratio_ledger, :administratio_mileage,
                           :administratio_members, :administratio_counter, :financio_and_adminland

      # A7 — Administratif › Caisse (`Api::V1::Administratio::CashController`).
      def self.administratio_cash_register
        {
          "/administratio/cash" => {
            "get" => {
              "summary" => "The cash box of one structure (#405: one per structure, created on first use as on the screen), as the " \
                           "Administratif « Caisse » screen. cash {id, name, structure_id, balance_cents (all movements, signed sum), " \
                           "total_in_cents, total_out_cents (all periods), year, period {from, to}, period_totals {count, in_cents, out_cents, " \
                           "net_cents}, cap, capped, movements [transaction + direction, frozen (cash_piece | bank | null: date, account and " \
                           "amount stay as the piece or the bank statement), fiscal_locked (in a closed fiscal year), deletable]}. Cents only, " \
                           "summed in the database. Movements of the fiscal year, not paginated (up to " \
                           "#{::Api::V1::Administratio::CashController::CAP}, `capped` says when there are more); totals cover all of them. " \
                           "Record a cash movement with POST /administratio/transactions and cash_account_id = cash.id; a movement dated in " \
                           "a closed fiscal year is refused with 422 fiscal_year_closed.",
              "parameters" => [
                param("structure_id", "integer", "One structure of the hub (404 otherwise); the hub's default structure when absent"),
                param("year", "integer", "Fiscal year: the structure's fiscal year starting that year, else the calendar year. " \
                                         "Absent: every date (the v2 screen must send the fiscal year of its bar)")
              ]
            }
          }
        }
      end

      # A8 — Administratif › Fournisseurs (`Api::V1::Administratio::SuppliersController`).
      def self.administratio_suppliers
        filters = [ param("structure_id", "integer", "One structure of the hub (404 otherwise); all structures when absent"),
                    param("year", "integer", "Calendar year of the pieces; every year when absent") ]
        record = "supplier {contact_id (null for a typed name), name, role (supplier | client | both), year, structure_id, " \
                "first_piece_on, last_piece_on, years, expenses_incl_vat_cents, expenses_excl_vat_cents, expenses_count, " \
                "revenues_incl_vat_cents, revenues_excl_vat_cents, revenues_count, to_pay_cents (all periods), to_collect_cents, " \
                "missing_receipts_count, contact {id, kind, organisation_name, first_name, last_name, vat_number, email, street, " \
                "postal_code, city, country} or null, recent_pieces [{type (expense | revenue), id, date, name, total_incl_vat_cents}] (8 at most)}"
        {
          "/administratio/suppliers" => {
            "get" => {
              "summary" => "The supplier directory of the Administratif screen: one row per counterpart of a piece (a contact of the hub, " \
                           "or a supplier name typed on expenses; clients included). Not paginated: up to #{::Api::V1::Administratio::SuppliersController::CAP} rows, `capped` says " \
                           "when the filter returns more. `totals` cover the whole filtered set. suppliers {year, structure_id, total_count, cap, " \
                           "capped, totals {expenses_excl_vat_cents, revenues_excl_vat_cents, to_pay_cents}, rows [{contact_id, name, role, " \
                           "pieces_count, expenses_excl_vat_cents, expenses_incl_vat_cents, expenses_count, revenues_excl_vat_cents, " \
                           "revenues_incl_vat_cents, revenues_count, to_pay_cents, last_piece_on, member, membership (en_ordre | echue | null), " \
                           "membership_until, semos_cents, vat_number, email, city}]}",
              "parameters" => filters + [
                param("q", "string", "Part of the name"),
                { "name" => "roles[]", "in" => "query", "schema" => { "type" => "array", "items" => { "type" => "string", "enum" => ::AdministratioSupplier::ROLES } } },
                param("sort", "string", ::AdministratioSupplier::SORTS.keys.join(" | ") + "; heaviest (excl. VAT) first when absent"),
                param("direction", "string", "asc | desc (default)")
              ]
            }
          },
          "/administratio/suppliers/{id}" => {
            "get" => { "summary" => "A supplier that is a contact of the hub, as the side panel shows it. #{record}",
                       "parameters" => [ param("id", "integer", location: "path", required: true) ] + filters }
          },
          "/administratio/suppliers/by-name" => {
            "get" => { "summary" => "A supplier known only by the name typed on expenses (case and edge spaces ignored). A name that " \
                                    "designates a single contact of the hub returns that contact's sheet. 422 name_required. #{record}",
                       "parameters" => [ param("name", "string", required: true) ] + filters }
          },
          "/administratio/suppliers/{id}/field" => {
            "patch" => { "summary" => "Edit ONE field of the contact's billing sheet, as the table cell does: field is " \
                                      "#{::Administratio::SuppliersController::INLINE_FIELDS.join(' | ')} (422 field_not_editable otherwise). " \
                                      "Same validations as the screen (VAT number normalised and checked); 422 invalid {field, value, messages}. " \
                                      "A contact carries no piece date: no closed fiscal year locks it. Returns contact and its directory row " \
                                      "recomputed for structure_id and year (row null when the contact has no piece).",
                         "parameters" => [ param("id", "integer", location: "path", required: true),
                                           param("field", "string", required: true), param("value", "string") ] + filters }
          }
        }
      end
    end
  end
end
