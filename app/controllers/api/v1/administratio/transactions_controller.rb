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
        GESTES = { expense: "reconcile", revenue: "reconcile", vat_declaration: "reconcile",
                   km: "reconcile_km", payment: "reconcile_inscription" }.freeze

        before_action :set_transaction, only: %i[show update destroy reconcile unreconcile ignore restore
                                                 reconcile_km reconcile_inscription propositions]

        def index
          scope = current_hub.transactions.includes(:cash_account).recent
          scope = scope.where(status: params[:status]) if params[:status].present?
          scope = scope.where(cash_account_id: params[:cash_account_id]) if params[:cash_account_id].present?
          if params[:q].present?
            pattern = "%#{Transaction.sanitize_sql_like(params[:q].strip)}%"
            scope = scope.where("counterpart ILIKE :p OR memo ILIKE :p", p: pattern)
          end
          scope = scope.where(date: Date.parse(params[:from])..) if params[:from].present?
          scope = scope.where(date: ..Date.parse(params[:to])) if params[:to].present?

          render json: TransactionResource.new(scope.offset(offset).limit(limit)).serialize
        rescue ArgumentError
          render_error("invalid", :unprocessable_content, messages: [ "from/to : dates invalides (YYYY-MM-DD)" ])
        end

        def show
          render json: TransactionResource.new(@transaction).serialize
        end

        # POST /transactions/:id/reconcile — document_type: Expense|Revenue|VatDeclaration, document_id.
        def reconcile
          doc = case params[:document_type]
          when "Expense" then current_hub.expenses.find_by(id: params[:document_id])
          when "Revenue" then current_hub.revenues.find_by(id: params[:document_id])
          when "VatDeclaration" then current_hub.vat_declarations.find_by(id: params[:document_id])
          end
          return render_error("document_not_found", :unprocessable_content, messages: [ "document introuvable dans ce hub" ]) unless doc
          return if geste_refuse?(:reconcile, doc)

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
          return if geste_refuse?(:unreconcile)

          @transaction.unreconcile!
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        def ignore
          return if geste_refuse?(:ignore)

          @transaction.update!(status: "ignored")
          render json: TransactionResource.new(@transaction).serialize
        end

        def restore
          return if geste_refuse?(:restore)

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

        def update
          @transaction.update!(transaction_params)
          render json: TransactionResource.new(@transaction).serialize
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
          return if geste_refuse?(:reconcile, claim)
          @transaction.reconcile_with_mileage_claim!(claim)
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        # POST /administratio/transactions/:id/reconcile_inscription — encaisser un
        # paiement en attente (inscription Academy / cotisation) du hub : recette
        # générée, paiement marqué payé, mouvement rapproché.
        def reconcile_inscription
          payment = Payment.where(status: "pending").find(params.require(:payment_id))
          return render_not_found unless payment.hub_id_for_reconciliation == current_hub.id
          return if geste_refuse?(:reconcile, payment)

          @transaction.reconcile_with_payment!(payment)
          render json: TransactionResource.new(@transaction.reload).serialize
        end

        # GET /administratio/transactions/:id/proposals — les pièces que l'écran
        # Rapprochement propose pour ce mouvement, notées par le MÊME moteur
        # (`Transaction::Propositions`) : niveau, score, raisons, alertes, écart de
        # date et de montant, et le geste qui rapproche (reconcile, reconcile_km,
        # reconcile_inscription). `evidente` dit celle qu'Entrée rapprocherait.
        def propositions
          moteur = ::Transaction::Propositions.new(current_hub, [ @transaction ])
          evidente = moteur.evidente(@transaction)
          render json: {
            transaction_id: @transaction.id,
            propositions: moteur.pour(@transaction).map { |p| proposition_json(p, evidente) }
          }
        end

        private

        def proposition_json(p, evidente)
          parametres = case p.kind
          when :km then { claim_id: p.record.id }
          when :payment then { payment_id: p.record.id }
          else { document_type: p.document_type, document_id: p.record.id }
          end
          {
            kind: p.kind, id: p.record.id, title: p.titre, date: p.date&.iso8601, days_apart: p.ecart_jours,
            counterparty: p.tiers, reference: p.reference, status: p.statut,
            amount_cents: p.montant_cents, amount_gap_cents: p.ecart_cents,
            level: p.niveau, score: p.score, reasons: p.raisons, warnings: p.alertes,
            obvious: evidente&.cle == p.cle,
            action: { method: "POST", path: "/administratio/transactions/#{@transaction.id}/#{GESTES.fetch(p.kind)}", params: parametres }
          }
        end

        # Toujours résoudre le compte via current_hub → aucune fuite inter-hubs.
        # Un `cash_account_id` donné mais introuvable dans le hub (un autre hub,
        # ou rien) est un 404 : jamais d'écriture en silence sur un autre compte
        # que celui demandé. Sans `cash_account_id` : la caisse du hub.
        def pick_account
          id = params[:cash_account_id]
          id.present? ? current_hub.cash_accounts.find(id) : CashAccount.caisse_for(current_hub)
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
        def geste_refuse?(geste, doc = nil)
          tx = @transaction
          code =
            case geste
            when :reconcile
              if tx.cash_generated? then "cash_piece_movement"
              elsif tx.reconciled? && tx.reconciled_document != doc then "movement_reconciled"
              elsif doc && sens_attendu(doc) != tx.direction then "direction_mismatch"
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
        # `Transaction::Propositions` : une dépense se paie (sortie), une recette
        # s'encaisse (entrée), une note de crédit l'inverse ; une déclaration TVA
        # à payer sort, un remboursement entre. Une note km se paie, un paiement
        # d'inscription s'encaisse.
        def sens_attendu(doc)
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
