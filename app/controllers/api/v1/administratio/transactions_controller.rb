module Api
  module V1
    module Administratio
      # Grand livre du hub courant + gestes de RAPPROCHEMENT (mandat autonomie
      # 2026-07-22) : lecture filtrée, rapprocher avec une dépense/recette,
      # défaire, écarter, restaurer. Mêmes invariants que l'UI (Transaction#
      # reconcile_with! pose le statut de la pièce ; unicité pièce↔mouvement).
      class TransactionsController < BaseController
        MAX_LIMIT = 200
        DEFAULT_LIMIT = 100
        ACTIONS = { expense: "reconcile", revenue: "reconcile", vat_declaration: "reconcile",
                   km: "reconcile_km", payment: "reconcile_inscription",
                   inscription: "reconcile_inscription" }.freeze
        # A5 — le tableau v1 des Mouvements. Ses onglets (`tab`) : le
        # rapprochement de chaque mouvement (`Administratio::TransactionsController::TABS`).
        TABS = ::Administratio::TransactionsController::TABS
        # Ses cellules modifiables (`inline_fields` v1) et celles qu'un
        # mouvement venu de la banque ou né d'une pièce payée en espèces garde
        # (`FROZEN_FIELDS`) : sa date, son compte et son montant sont ceux de
        # l'extrait ou de la pièce.
        FIELDS = ::Administratio::TransactionRow::FIELDS
        FROZEN_FIELDS = ::Administratio::TransactionRow::FROZEN_FIELDS
        # `all=true` : tout le filtre, sans pagination ; au-delà, `capped` le dit.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs

        before_action :set_transaction, only: %i[show update destroy reconcile unreconcile ignore restore
                                                 reconcile_km reconcile_inscription reconcile_registrations
                                                 propositions field]

        # GET /administratio/transactions — la forme paginée d'avant, plus ce
        # que le tableau v1 sait : onglets et compteurs, exercice, totaux des
        # entrées et des sorties sur tout le filtre, et de quoi dessiner chaque
        # ligne sans appel par ligne.
        def index
          base = current_hub.transactions
          base = base.where(cash_account_id: params[:cash_account_id]) if params[:cash_account_id].present?
          if params[:q].present?
            pattern = "%#{Transaction.sanitize_sql_like(params[:q].strip)}%"
            base = base.where("counterpart ILIKE :p OR memo ILIKE :p OR category ILIKE :p", p: pattern)
          end
          base = base.where(date: Date.parse(params[:from])..) if params[:from].present?
          base = base.where(date: ..Date.parse(params[:to])) if params[:to].present?
          base = base.where(date: Date.new(annee).all_year) if annee
          counts = TABS.index_with { |the_tab| tab_filter(base, the_tab).count }
          scope = base
          scope = scope.where(status: params[:status]) if params[:status].present?
          tab = params[:tab].presence_in(TABS)
          scope = tab_filter(scope, tab) if tab

          total = scope.count
          all = ActiveModel::Type::Boolean.new.cast(params[:all])
          rows = scope.includes(:cash_account, :reconciled_document).recent
          rows = all ? rows.limit(plafond) : rows.offset(offset).limit(limit)
          closings = closed_fiscal_years

          render json: {
            transactions: rows.map { |tx| row_json(tx, closings) },
            # Les comptes du hub : le filtre, la cellule `cash_account_id` et la saisie.
            accounts: current_hub.cash_accounts.ordered.map { |a| { id: a.id, name: a.name, kind: a.kind } },
            year: annee, tab: tab, counts_by_tab: counts, count_all: base.count,
            totals: { count: total, credit_cents: scope.credits.sum(:amount_cents), debit_cents: scope.debits.sum(:amount_cents).abs },
            category_labels: current_hub.transactions.where.not(category: [ nil, "" ]).distinct.order(:category).limit(200).pluck(:category),
            cap: (plafond if all), capped: (total > plafond if all)
          }.compact
        rescue ArgumentError
          render_error("invalid", :unprocessable_content, messages: [ "from/to : dates invalides (YYYY-MM-DD)" ])
        end

        def show
          render json: { transaction: row_json(@transaction, closed_fiscal_years) }
        end

        # POST /transactions/:id/reconcile — document_type: Expense|Revenue|VatDeclaration, document_id.
        def reconcile
          doc = case params[:document_type]
          when "Expense" then current_hub.expenses.find_by(id: params[:document_id])
          when "Revenue" then current_hub.revenues.find_by(id: params[:document_id])
          when "VatDeclaration" then current_hub.vat_declarations.find_by(id: params[:document_id])
          end
          return render_error("document_not_found", :unprocessable_content, messages: [ "document introuvable dans ce hub" ]) unless doc
          return if action_refused?(:reconcile, doc)

          # `partial: true` — plusieurs virements peuvent solder UNE pièce (paiement
          # en tranches, ex. acompte design payé en 2 fois). Sans ce flag, une pièce
          # déjà rapprochée est refusée (garde anti-doublon).
          already = Transaction.find_by(reconciled_document: doc)
          if already && already.id != @transaction.id && params[:partial].blank?
            return render_error("document_already_reconciled", :unprocessable_content, transaction_id: already.id,
                                                                                   messages: [ "pièce déjà rapprochée (transaction ##{already.id}). Pour un paiement en tranches, passer partial: true" ])
          end
          @transaction.reconcile_with!(doc)
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        def unreconcile
          return if action_refused?(:unreconcile)

          @transaction.unreconcile!
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        def ignore
          return if action_refused?(:ignore)

          @transaction.update!(status: "ignored")
          render json: TransactionResource.new(@transaction).serialize
        end

        def restore
          return if action_refused?(:restore)

          @transaction.update!(status: "unmatched")
          render json: TransactionResource.new(@transaction).serialize
        end

        # ── Parité interface ↔ API (2026-10-05) — saisie manuelle du grand livre ──
        # Le grand livre de l'écran accepte la saisie, la correction et la
        # suppression d'un mouvement : l'API aussi, par les mêmes appels de modèle.

        # POST /administratio/transactions — montant POSITIF (`amount_cents` ou
        # `amount_euros`) + sens `direction` (in|out) ; un `amount_cents` déjà signé
        # garde son signe. Compte : `cash_account_id` du hub, sinon la caisse.
        def create
          transaction = pick_account.transactions.create!(transaction_params)
          render json: TransactionResource.new(transaction).serialize, status: :created
        end

        # PATCH — comme le panneau v1 : un mouvement venu de la banque ou né
        # d'une pièce garde sa date, son sens, son montant et son compte (422
        # movement_frozen, rien n'est écrit) ; un autre peut changer de compte,
        # résolu dans le hub.
        def update
          direction = @transaction.direction
          @transaction.assign_attributes(transaction_params)
          # Un montant seul, positif, garde le sens du mouvement : sans ça, corriger
          # le montant d'une sortie en ferait une entrée. Un `amount_cents` déjà
          # négatif dit lui-même la sortie.
          @transaction.direction = direction if params[:direction].blank? && !params[:amount_cents].to_s.strip.start_with?("-")
          if params[:cash_account_id].present?
            @transaction.cash_account = current_hub.cash_accounts.find(params[:cash_account_id])
          end
          # Le sens n'est appliqué au montant qu'à la validation (`apply_direction`) :
          # on valide d'abord pour voir ce qui changerait vraiment.
          @transaction.valid?
          if (frozen = frozen_state(@transaction)) && (keys = touched_frozen_fields(@transaction)).any?
            return render_error("movement_frozen", :unprocessable_content, reason: frozen, fields: keys)
          end

          @transaction.save!
          render json: TransactionResource.new(@transaction).serialize
        end

        # PATCH /administratio/transactions/:id/field {field, value} — UNE
        # cellule du tableau v1, avec sa liste blanche et ses refus.
        def field
          field = params[:field].to_s
          return render_error("field_not_editable", :unprocessable_content, fields: FIELDS) unless FIELDS.include?(field)
          if FROZEN_FIELDS.include?(field) && (frozen = frozen_state(@transaction))
            return render_error("movement_frozen", :unprocessable_content, reason: frozen, fields: [ field ])
          end

          raw = params[:value]
          case field
          when "credit", "debit"
            # Lu par `EnteredAmount`, comme toute saisie de montant : « 1 234,56 »
            # et « 12.345,67 » se lisent, « 12,345 », « 1.234 » ou « abc » ne se
            # lisent pas (jamais arrondi en silence), zéro non plus.
            text = raw.to_s.gsub(/[[:space:]€]/, "").delete_prefix("-").delete_prefix("−")
            cents = EnteredAmount.cents(text)
            unless cents&.positive?
              return render_error("invalid", :unprocessable_content, field: field, value: raw.to_s,
                                                                      messages: [ I18n.t("administratio.liste.en_ligne.montant_invalide") ])
            end
            @transaction.update!(direction: (field == "credit" ? "in" : "out"), amount_cents: cents)
          when "cash_account_id" then @transaction.update!(cash_account: current_hub.cash_accounts.find(raw))
          when "memo" then @transaction.update!(memo: raw.to_s.strip.presence)
          when "counterpart", "category" then @transaction.update!(field => raw.to_s.strip) # NOT NULL, vide = ""
          when "date"
            date = begin
              raw.presence && Date.iso8601(raw.to_s)
            rescue Date::Error
              return render_error("invalid", :unprocessable_content, field: field, value: raw.to_s, messages: [ "date : YYYY-MM-DD" ])
            end
            @transaction.update!(date: date)
          end
          render json: { transaction: row_json(@transaction.reload, closed_fiscal_years) }
        end

        # Audit comptable 2026-10-20 — même garde que l'écran : 422 si le mouvement
        # est rapproché ou né d'une pièce payée en espèces, motif (`reason`) exigé.
        def destroy
          @transaction.deletion_reason = params[:reason]
          @transaction.destroy!
          head :no_content
        rescue ActiveRecord::RecordNotDestroyed => e
          render_undeletable(e.record)
        end

        # POST /administratio/transactions/:id/reconcile_km — payer une note de frais
        # km APPROUVÉE (sa dépense est générée ou soldée) et rapprocher ce mouvement.
        def reconcile_km
          claim = current_hub.mileage_claims.with_status("approved").find(params.require(:claim_id))
          return if action_refused?(:reconcile, claim)
          @transaction.reconcile_with_mileage_claim!(claim)
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        # POST /administratio/transactions/:id/reconcile_inscription — encaisser un
        # paiement en attente (inscription Academy / cotisation) du hub : recette
        # générée, paiement marqué payé, mouvement rapproché.
        # Ou une inscription avec un solde dû (`participant_id`) : le paiement du
        # montant reçu est posé puis encaissé.
        def reconcile_inscription
          if params[:participant_id].present?
            participant = Participant.find(params[:participant_id])
            return render_not_found unless participant.bucket&.hub_id == current_hub.id
            return if action_refused?(:reconcile)

            @transaction.reconcile_with_registration!(participant)
          else
            payment = Payment.where(status: "pending").find(params.require(:payment_id))
            return render_not_found unless payment.hub_id_for_reconciliation == current_hub.id
            return if action_refused?(:reconcile, payment)

            @transaction.reconcile_with_payment!(payment)
          end
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        # POST /administratio/transactions/:id/reconcile_registrations
        # { registrations: [{ participant_id, amount_cents }] } : one incoming
        # transfer shared among several registrations of ONE activity. The shares add
        # up to the movement; each registration is credited, one revenue is booked.
        def reconcile_registrations
          return if action_refused?(:reconcile)
          return render_error("direction_mismatch", :unprocessable_content) unless @transaction.credit?

          rows = params.permit(registrations: %i[participant_id amount_cents]).fetch(:registrations, [])
          people = Participant.includes(recording: :bucket).where(id: rows.pluck(:participant_id)).index_by(&:id)
          shares = rows.map { |row| [ people[row[:participant_id].to_i], row[:amount_cents].to_i ] }
          return render_not_found unless shares.all? { |person, _| person&.bucket&.hub_id == current_hub.id }

          @transaction.reconcile_with_registrations!(shares)
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        # GET /administratio/transactions/:id/proposals — les pièces que l'écran
        # Rapprochement propose pour ce mouvement, notées par le MÊME moteur
        # (`Transaction::ProposalsList`) : niveau, score, raisons, alertes, écart de
        # date et de montant, et le geste qui rapproche (reconcile, reconcile_km,
        # reconcile_inscription). `evidente` dit celle qu'Entrée rapprocherait.
        def propositions
          engine = ::Transaction::ProposalsList.new(current_hub, [ @transaction ])
          obvious = engine.evidente(@transaction)
          render json: {
            transaction_id: @transaction.id,
            propositions: engine.pour(@transaction).map { |p| proposal_json(p, obvious) }
          }
        end

        private

        def annee
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        def tab_filter(scope, tab)
          case tab
          when "to_reconcile" then scope.to_reconcile
          when "reconciled" then scope.where.not(reconciled_document_id: nil)
          when "ignored" then scope.where(status: "ignored")
          when "cash" then scope.where.not(source: "manual")
          end
        end

        def frozen_state(tx) = ::Administratio::TransactionRow.frozen_state(tx)

        def touched_frozen_fields(tx)
          { "date" => tx.date_changed?, "amount" => tx.amount_cents_changed?, "cash_account_id" => tx.cash_account_id_changed? }
            .select { |_, change| change }.keys
        end

        # Les exercices clôturés du hub, par structure, lus une fois par requête.
        def closed_fiscal_years = ::Administratio::TransactionRow.clotures(current_hub)

        # Une ligne du tableau v1 (`transactions/_rangee.html.erb`), partagée
        # avec la Caisse (`Administratio::TransactionRow`).
        def row_json(tx, closings) = ::Administratio::TransactionRow.as_json(tx, closings)

        def proposal_json(p, obvious)
          parameters = case p.kind
          when :km then { claim_id: p.record.id }
          when :payment then { payment_id: p.record.id }
          when :inscription then { participant_id: p.record.id }
          else { document_type: p.document_type, document_id: p.record.id }
          end
          {
            kind: p.kind, id: p.record.id, title: p.titre, date: p.date&.iso8601, days_apart: p.ecart_jours,
            counterparty: p.tiers, reference: p.reference, status: p.statut,
            amount_cents: p.montant_cents, amount_gap_cents: p.ecart_cents,
            level: p.niveau, score: p.score, reasons: p.raisons, warnings: p.alertes,
            obvious: obvious&.cle == p.cle,
            action: { method: "POST", path: "/administratio/transactions/#{@transaction.id}/#{ACTIONS.fetch(p.kind)}", params: parameters }
          }
        end

        # Toujours résoudre le compte via current_hub → aucune fuite inter-hubs.
        # Un `cash_account_id` donné mais introuvable dans le hub (un autre hub,
        # ou rien) est un 404 : jamais d'écriture en silence sur un autre compte
        # que celui demandé. Sans `cash_account_id` : la caisse du hub.
        def pick_account
          id = params[:cash_account_id]
          id.present? ? current_hub.cash_accounts.find(id) : CashAccount.cash_register_for(current_hub)
        end

        def transaction_params
          params.permit(:amount_cents, :amount_euros, :direction, :date, :counterpart, :memo, :category)
        end

        def set_transaction
          @transaction = current_hub.transactions.find(params[:id])
        end

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Pagination par décalage, comme /recordings : itérer offset += limit
        # jusqu'à une page plus courte que limit.
        def offset = [ params[:offset].to_i, 0 ].max

        # A6 : les gestes du Rapprochement refusent, sous un code nommé, ce que
        # l'écran n'offre pas : l'écran ne propose de rapprocher ou d'écarter
        # qu'un mouvement saisi en attente, de remettre qu'un écarté, de défaire
        # qu'un rapproché. Le verrou d'exercice, lui, vient du modèle
        # (`fiscal_year_closed`, par `render_invalid`). Rend true quand il a refusé.
        def action_refused?(action, doc = nil)
          tx = @transaction
          code =
            case action
            when :reconcile
              if tx.cash_generated? then "cash_piece_movement"
              elsif tx.reconciled? && tx.reconciled_document != doc then "movement_reconciled"
              elsif doc && expected_direction(doc) != tx.direction then "direction_mismatch"
              end
            when :ignore
              if tx.cash_generated? then "cash_piece_movement"
              elsif tx.reconciled? then "movement_reconciled"
              end
            when :restore then "movement_not_ignored" unless tx.status == "ignored"
            when :unreconcile then "movement_not_reconciled" unless tx.reconciled?
            end
          return false unless code

          render_error(code, :unprocessable_content)
          true
        end

        # Le sens qu'une pièce attend du mouvement qui la solde, comme
        # `Transaction::ProposalsList` : une dépense se paie (sortie), une recette
        # s'encaisse (entrée), une note de crédit l'inverse ; une déclaration TVA
        # à payer sort, un remboursement entre. Une note km se paie, un paiement
        # d'inscription s'encaisse.
        def expected_direction(doc)
          case doc
          when ::Expense then doc.total_incl_vat_cents.to_i.negative? ? "in" : "out"
          when ::Revenue then doc.total_incl_vat_cents.to_i.negative? ? "out" : "in"
          when ::VatDeclaration then doc.balance_cents.to_i.negative? ? "in" : "out"
          when ::MileageClaim then "out"
          when ::Payment then "in"
          end
        end
      end
    end
  end
end
