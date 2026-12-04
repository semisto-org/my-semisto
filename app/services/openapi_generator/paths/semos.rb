class OpenapiGenerator
  module Paths
    # API Semos (epic #826, ISC-1600). Les règles du hub, MON portefeuille et
    # Finances › Semos, en lecture : écrire dans le registre reste un geste du
    # membre dans My Semisto (confirmation explicite, P33) ou un passage de nuit.
    # Routé dans `config/routes.rb` (namespace api/v1).
    module Semos
      CENTI = "Amounts are in centi-Semos (100 = 1 Semos); rates in basis points (100 = 1 %).".freeze

      def self.paths
        {
          "/semos/policies" => {
            "get" => { "summary" => "The hub's Semos rules, oldest first: effective_from, status (past|current|upcoming), " \
                                    "monthly demurrage, invoice fee to the common pot, supplies fee, client share, initial " \
                                    "credit, member floor (overdraft), reference hourly rate, history spread. current_id " \
                                    "names the rule in force; charter_version the charter members accept. A rule is never " \
                                    "edited: a new one is set at an announced date. Any token of the hub. #{CENTI}" }
          },
          "/semos/policies/{id}" => { "get" => { "summary" => "One Semos rule of the hub. #{CENTI}" } },
          "/my/semos" => {
            "get" => { "summary" => "The bearer's own Semos wallet in the token's hub (null if not activated there): status " \
                                    "(active|frozen|closed), balance, floor, spendable (balance − floor), hours and client " \
                                    "share waiting for the next night, hours held for review by the nightly control (held_hours_cents), next " \
                                    "demurrage estimate, recognised history (hours " \
                                    "before opening, granted so far, next monthly credit) and the charter accepted. " \
                                    "semos_open says whether Semos are open in the hub. Never anyone else's balance (D13). " \
                                    "Activating, accepting the charter, sending Semos and buying stay member gestures in My " \
                                    "Semisto. #{CENTI}" }
          },
          "/my/semos/entries" => {
            "get" => { "summary" => "The bearer's wallet statement, newest first: kind, label, detail (other party and memo), " \
                                    "signed amount_cents, balance_after_cents. limit (default 50, max 200) and offset page " \
                                    "it; total counts every line. 404 no_wallet without a wallet in the hub. #{CENTI}",
                       "parameters" => [ query("limit", type: "integer"), query("offset", type: "integer") ] }
          },
          "/my/semos/wallet" => {
            "get" => { "summary" => "« Mes Semos » as the My Semisto screen shows it (v2 app): the bearer's own wallet " \
                                    "wherever it is domiciled (a wallet is global, not per hub). etat = portefeuille " \
                                    "(wallet: status, balance, floor, hours and client share waiting for the night, held " \
                                    "hours, next demurrage estimate, recognised history, nouvelle_charte when a newer " \
                                    "charter version awaits acceptance), activation (no wallet yet, Semos open in the " \
                                    "member's oldest hub that has them: charter_version, initial_credit_cents when it " \
                                    "would be granted) or pas_ouvert. aujourdhui is the server's date. The token's hub " \
                                    "(X-Hub-Id or the token's default) is ignored: the wallet is read wherever it is " \
                                    "domiciled, as the screen does. 403 " \
                                    "asbl_members_only for anyone who is not a member of the association. Read only. #{CENTI}" }
          },
          "/my/semos/wallet/entries" => {
            "get" => { "summary" => "The statement of that wallet, newest first, as the screen shows it: occurred_on, kind, " \
                                    "label, detail (other party's name and memo, nothing more), signed amount_cents, " \
                                    "balance_after_cents. limit (default 50, max 200) and offset page it; total counts " \
                                    "every line; a limit that is not a number falls back to 50. Ignores the token's hub, like " \
                                    "/my/semos/wallet. 404 no_wallet without a wallet. #{CENTI}",
                       "parameters" => [ query("limit", type: "integer", minimum: 1, maximum: 200, default: 50),
                                         query("offset", type: "integer", minimum: 0, default: 0) ] }
          },
          "/my/semos/transfer" => {
            "get" => { "summary" => "« Envoyer des Semos » as the My Semisto screen fills it: status (active|frozen) of the " \
                                    "bearer's own wallet, balance_cents, spendable_cents (balance minus floor, never below 0), " \
                                    "memo_max, and recipients [{id, name, city, initials, color, avatar_url}]: members listed in " \
                                    "the directory whose wallet is active in the same hub as the bearer's, the bearer excluded, " \
                                    "by name. Ignores the token's hub, like /my/semos/wallet. Scope projecto. 403 " \
                                    "asbl_members_only, 404 no_wallet. #{CENTI}" }
          },
          "/my/semos/transfers" => {
            "post" => { "summary" => "Send Semos to another member, immediately and for good (P33): recipient_id (one of the " \
                                     "recipients above), amount (a positive decimal string to the hundredth, « 2 », « 1,5 » or " \
                                     "« 0.25 »), memo (required, at most memo_max characters), confirm (true, the screen's " \
                                     "checkbox), and an Idempotency-Key header (16 to 100 letters, digits, - or _), one per filled " \
                                     "form: a replay with the same key answers 200 with the first result and writes nothing, " \
                                     "422 idempotency_key_required without one. The recipient is told by email. 201 {entry_id, " \
                                     "amount_cents, recipient_name, message}. Scope projecto. A gesture of the screen only: 403 screen_only for a Bearer token, 403 " \
                                     "impersonation_refused while impersonating, 422 confirm_required, 422 transfer_refused " \
                                     "{message} (no recipient, oneself, another hub, a bad amount, no memo, a memo too long, " \
                                     "below the floor, a frozen wallet). 403 asbl_members_only, 404 no_wallet. #{CENTI}" }
          },
          "/my/semos/charter" => {
            "get" => { "summary" => "The Semos charter in force for the bearer (v1 /my/semos/charter): title, version, articles [{number, " \
                                    "title, body}], accepted {version, on, text} or null (the last version the bearer accepted), " \
                                    "gesture (activate when the bearer has no wallet yet, accept when a newer version awaits the " \
                                    "bearer's agreement, null otherwise) and initial_credit_cents (with activate, when the " \
                                    "activation credit would be granted). Ignores the token's hub, like /my/semos/wallet. 403 " \
                                    "asbl_members_only, 404 not_open while Semos are not open for the bearer. #{CENTI}" }
          },
          "/my/semos/activation" => {
            "post" => { "summary" => "Activate the bearer's own wallet, which is accepting the charter (article 12): charter_version " \
                                     "(the version read) and confirm (true, the screen's « J'ai lu la charte » checkbox). The wallet " \
                                     "opens in the hub of the bearer's oldest membership where Semos are open, with the activation " \
                                     "credit when it is the bearer's first wallet. 201 {my_semos_charter, message}. A gesture of the " \
                                     "screen only: 403 screen_only for a Bearer token, 403 impersonation_refused while impersonating, " \
                                     "422 confirm_required, 422 charter_refused {message} (a charter changed since it was read, a " \
                                     "wallet already open). 403 asbl_members_only, 404 not_open." }
          },
          "/my/semos/charter_acceptance" => {
            "post" => { "summary" => "Accept the newer charter version: charter_version and confirm, as /my/semos/activation. 200 " \
                                     "{my_semos_charter, message}; accepting a version already accepted changes nothing. Screen " \
                                     "only (403 screen_only), 403 impersonation_refused, 422 confirm_required, 422 charter_refused " \
                                     "{message} (no wallet, a charter changed since it was read). 403 asbl_members_only, 404 not_open." }
          },
          "/my/semos/guide" => {
            "get" => { "summary" => "The Semos guide's contents (v1 /my/semos/guide): chapters [{key, number, title, summary}], with " \
                                    "values read from the rule in force. With q (at most 100 characters, accents and case ignored), " \
                                    "results lists the chapters whose text contains it (null without q). 403 asbl_members_only, 404 " \
                                    "not_open while Semos are not open for the bearer.",
                       "parameters" => [ query("q") ] }
          },
          "/my/semos/guide/{chapter}" => {
            "get" => { "summary" => "One chapter of the guide (#{SemosGuide::CHAPTERS.join(", ")}): key, number, title, summary, " \
                                    "paragraphs [{text, soon (not yet in service)}], personal (what it means for the bearer: next " \
                                    "demurrage, what can still be spent, caps left, charter accepted, history recognised), " \
                                    "invite_to_activate (no wallet), and by chapter charter {title, articles}, outlets [{id, title, " \
                                    "pole, price_cents, limits}], journal [{date, date_text, lines, upcoming}] or questions [{question, " \
                                    "answer}] (null elsewhere), previous and next {key, number, title, summary} or null. 404 not_found " \
                                    "for an unknown chapter. 403 asbl_members_only, 404 not_open. #{CENTI}",
                       "parameters" => [ { "name" => "chapter", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => SemosGuide::CHAPTERS } } ] }
          },
          "/my/semos/outlets/{id}" => {
            "get" => { "summary" => "A pole's outlet in the marketplace (v1 /my/marketplace/semisto/{id}): title, description, pole, " \
                                    "price_cents, promo_offer, details [{kind (cap|stock|until), text}], wallet {status, balance_cents, " \
                                    "spendable_cents} (null without a wallet or with a wallet in another hub), purchase {state " \
                                    "(no_wallet|other_hub|not_on_sale|sold_out|cap_reached|frozen|open), message, max_quantity and " \
                                    "confirm when open}, vouchers [the bearer's last 30 vouchers for it: code, title, quantity, pole, " \
                                    "created_on, date_text, amount_cents, status (pending|honored|cancelled), status_label, " \
                                    "promo_codes [{code, used, label}]]. Outlets of the hubs the bearer is an ASBL member of only; one " \
                                    "no longer on sale stays readable while the bearer holds vouchers for it, 404 not_found otherwise. " \
                                    "Scope projecto. 403 asbl_members_only. #{CENTI}",
                       "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
          },
          "/my/semos/outlets/{id}/purchases" => {
            "post" => { "summary" => "Buy from that outlet, immediately and for good (P33): quantity (1 to " \
                                     "#{::Semos::Purchase::MAX_QUANTITY}), confirm (true, the screen's checkbox), and an Idempotency-Key " \
                                     "header (16 to 100 letters, digits, - or _), one per filled form: a replay answers 200 with the " \
                                     "first voucher and writes nothing, 409 idempotency_key_reused when that key bought something " \
                                     "else, 422 idempotency_key_required without one. 201 {my_semos_outlet, purchase {code, " \
                                     "message}}. Scope projecto. A gesture of the screen only: 403 screen_only for a Bearer token, 403 " \
                                     "impersonation_refused while impersonating, 422 confirm_required, 422 purchase_refused {message} " \
                                     "(quantity, not on sale, sold out, cap reached, below the floor, frozen wallet, another hub). 404 " \
                                     "no_wallet, 404 not_found, 403 asbl_members_only. #{CENTI}",
                       "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
          },
          "/financio/semos" => {
            "get" => { "summary" => "Finances › Semos, the steering board (same figures as the screen): money in " \
                                    "circulation, common pot, active wallets, wallets at the floor, ledger chain check, and " \
                                    "month by month (last 12, newest first) Semos created (by channel), exchanged between " \
                                    "members, melted, absorbed by outlets (by pole), honoured by poles, with the " \
                                    "absorbed/created ratio (target 0.8); recognised history in totals. Totals only, never " \
                                    "an individual balance (D13). Scope financio. #{CENTI}" }
          },
          "/financio/semos/flags" => {
            "get" => { "summary" => "What the nightly control held (ISC-1610), newest first, max 200: kind (day_total: over " \
                                    "12 h in a day; week_total: over 60 h in a week; duplicate: same line twice; " \
                                    "chain_broken: the ledger hash chain no longer verifies), status (pending: held, not " \
                                    "credited; cleared: credited the next night; rejected: never credited as is; lifted: " \
                                    "the member corrected the entry), reason in French, the held line (worked_on, hours), own " \
                                    "(true when the line is the bearer's: someone else must decide). Filter with status. Scope financio.",
                       "parameters" => [ query("status", enum: SemosFlag::STATUSES) ] }
          },
          "/financio/semos/flags/{id}/clear" => {
            "patch" => { "summary" => "Clear a held line (pending or rejected): it is credited the next night and the member " \
                                      "is told by email. 409 already_reviewed otherwise." \
                                      " 403 own_flag when the line is the bearer's own (nobody reviews their own hours, even with the Finances right or as hub admin). Scope financio." }
          },
          "/financio/semos/flags/{id}/reject" => {
            "patch" => { "summary" => "Reject a pending held line with a note (required, 422 note_required) that the member " \
                                      "receives by email: the line is never credited as is. Talk to the member first. " \
                                      "409 already_reviewed otherwise." \
                                      " 403 own_flag when the line is the bearer's own (nobody reviews their own hours, even with the Finances right or as hub admin). Scope financio.",
                         "parameters" => [ query("note", required: true) ] }
          }
        }
      end

      def self.schemas
        {
          "SemosPolicy" => {
            "type" => "object",
            "properties" => {
              "id" => { "type" => "integer" },
              "effective_from" => { "type" => "string", "format" => "date" },
              "status" => { "type" => "string", "enum" => %w[past current upcoming] },
              "demurrage_rate_bp" => { "type" => "integer", "description" => "Monthly demurrage on a positive balance" },
              "invoice_fee_rate_bp" => { "type" => "integer", "description" => "Share of each paid invoice to the common pot" },
              "supplies_fee_rate_bp" => { "type" => "integer", "description" => "Same, on the nursery's sales" },
              "client_share_rate_bp" => { "type" => "integer", "description" => "Share of a paid design invoice given to the client" },
              "initial_credit_cents" => { "type" => "integer", "description" => "Credit received once, at activation" },
              "member_floor_cents" => { "type" => "integer", "description" => "Lowest balance allowed (≤ 0)" },
              "reference_hourly_rate_cents" => { "type" => "integer", "description" => "Euro cents per Semos, for the client share" },
              "history_spread_months" => { "type" => "integer", "description" => "Months over which pre-opening hours are credited" },
              "note" => { "type" => "string", "nullable" => true }
            }
          }
        }
      end

      def self.query(name, type: "string", required: false, **schema)
        { "name" => name, "in" => "query", "required" => required, "schema" => { "type" => type, **schema } }
      end
    end
  end
end
