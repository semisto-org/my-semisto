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
        # A5 — le tableau v1 des Mouvements. Ses onglets (`tab`) : le
        # rapprochement de chaque mouvement (`Administratio::TransactionsController::ONGLETS`).
        TABS = ::Administratio::TransactionsController::ONGLETS
        # Ses cellules modifiables (`champs_en_ligne` v1) et celles qu'un
        # mouvement venu de la banque ou né d'une pièce payée en espèces garde
        # (`CHAMPS_FIGES`) : sa date, son compte et son montant sont ceux de
        # l'extrait ou de la pièce.
        FIELDS = %w[date cash_account_id counterpart memo category credit debit].freeze
        FROZEN_FIELDS = ::Administratio::TransactionsController::CHAMPS_FIGES
        # `all=true` : tout le filtre, sans pagination ; au-delà, `capped` le dit.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs

        before_action :set_transaction, only: %i[show update destroy reconcile unreconcile ignore restore
                                                 reconcile_km reconcile_inscription propositions field]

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
          counts = TABS.index_with { |onglet| filtre_onglet(base, onglet).count }
          scope = base
          scope = scope.where(status: params[:status]) if params[:status].present?
          tab = params[:tab].presence_in(TABS)
          scope = filtre_onglet(scope, tab) if tab

          total = scope.count
          tout = ActiveModel::Type::Boolean.new.cast(params[:all])
          lignes = scope.includes(:cash_account, :reconciled_document).recent
          lignes = tout ? lignes.limit(plafond) : lignes.offset(offset).limit(limit)
          clotures = exercices_clotures

          render json: {
            transactions: lignes.map { |tx| ligne_json(tx, clotures) },
            # Les comptes du hub : le filtre, la cellule `cash_account_id` et la saisie.
            accounts: current_hub.cash_accounts.ordered.map { |a| { id: a.id, name: a.name, kind: a.kind } },
            year: annee, tab: tab, counts_by_tab: counts, count_all: base.count,
            totals: { count: total, credit_cents: scope.credits.sum(:amount_cents), debit_cents: scope.debits.sum(:amount_cents).abs },
            category_labels: current_hub.transactions.where.not(category: [ nil, "" ]).distinct.order(:category).limit(200).pluck(:category),
            cap: (plafond if tout), capped: (total > plafond if tout)
          }.compact
        rescue ArgumentError
          render_error("invalid", :unprocessable_content, messages: [ "from/to : dates invalides (YYYY-MM-DD)" ])
        end

        def show
          render json: { transaction: ligne_json(@transaction, exercices_clotures) }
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

        # PATCH — comme le panneau v1 : un mouvement venu de la banque ou né
        # d'une pièce garde sa date, son sens, son montant et son compte (422
        # movement_frozen, rien n'est écrit) ; un autre peut changer de compte,
        # résolu dans le hub.
        def update
          sens = @transaction.direction
          @transaction.assign_attributes(transaction_params)
          # Un montant seul, positif, garde le sens du mouvement : sans ça, corriger
          # le montant d'une sortie en ferait une entrée. Un `amount_cents` déjà
          # négatif dit lui-même la sortie.
          @transaction.direction = sens if params[:direction].blank? && !params[:amount_cents].to_s.strip.start_with?("-")
          if params[:cash_account_id].present?
            @transaction.cash_account = current_hub.cash_accounts.find(params[:cash_account_id])
          end
          # Le sens n'est appliqué au montant qu'à la validation (`apply_direction`) :
          # on valide d'abord pour voir ce qui changerait vraiment.
          @transaction.valid?
          if (fige = gel(@transaction)) && (touches = champs_figes_touches(@transaction)).any?
            return render_error("movement_frozen", :unprocessable_content, reason: fige, fields: touches)
          end

          @transaction.save!
          render json: TransactionResource.new(@transaction).serialize
        end

        # PATCH /administratio/transactions/:id/field {field, value} — UNE
        # cellule du tableau v1, avec sa liste blanche et ses refus.
        def field
          champ = params[:field].to_s
          return render_error("field_not_editable", :unprocessable_content, fields: FIELDS) unless FIELDS.include?(champ)
          if FROZEN_FIELDS.include?(champ) && (fige = gel(@transaction))
            return render_error("movement_frozen", :unprocessable_content, reason: fige, fields: [ champ ])
          end

          brut = params[:value]
          case champ
          when "credit", "debit"
            # Lu comme toute saisie de montant (`MontantSaisi`) : « 1 234,56 » et
            # « 12.345,67 » passent, « 1.234 » ou « abc » sont refusés.
            texte = brut.to_s.gsub(/[[:space:]€]/, "").delete_prefix("-").delete_prefix("−")
            if MontantSaisi.cents(texte).nil?
              return render_error("invalid", :unprocessable_content, field: champ, value: brut.to_s,
                                                                      messages: [ I18n.t("administratio.liste.en_ligne.montant_invalide") ])
            end
            @transaction.update!(direction: (champ == "credit" ? "in" : "out"), amount_euros: texte)
          when "cash_account_id" then @transaction.update!(cash_account: current_hub.cash_accounts.find(brut))
          when "memo" then @transaction.update!(memo: brut.to_s.strip.presence)
          when "counterpart", "category" then @transaction.update!(champ => brut.to_s.strip) # NOT NULL, vide = ""
          when "date"
            date = begin
              brut.presence && Date.iso8601(brut.to_s)
            rescue Date::Error
              return render_error("invalid", :unprocessable_content, field: champ, value: brut.to_s, messages: [ "date : YYYY-MM-DD" ])
            end
            @transaction.update!(date: date)
          end
          render json: { transaction: ligne_json(@transaction.reload, exercices_clotures) }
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

        def annee
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        def filtre_onglet(scope, onglet)
          case onglet
          when "to_reconcile" then scope.to_reconcile
          when "reconciled" then scope.where.not(reconciled_document_id: nil)
          when "ignored" then scope.where(status: "ignored")
          when "cash" then scope.where.not(source: "manual")
          end
        end

        # « cash_piece » : né d'une pièce payée en espèces ; « bank » : venu d'un
        # extrait (règle v1 `mouvement_fige`).
        # « reconciled » : rapproché d'une pièce, son montant et sa date sont ceux
        # que la pièce a soldés ; on défait le rapprochement avant de les changer.
        def gel(tx)
          if tx.cash_generated? then "cash_piece"
          elsif tx.bank_ref.present? then "bank"
          elsif tx.reconciled? then "reconciled"
          end
        end

        def champs_figes_touches(tx)
          { "date" => tx.date_changed?, "amount" => tx.amount_cents_changed?, "cash_account_id" => tx.cash_account_id_changed? }
            .select { |_, change| change }.keys
        end

        # Les exercices clôturés du hub, par structure, lus une fois par requête.
        def exercices_clotures
          current_hub.fiscal_years.closed.pluck(:structure_id, :starts_on, :ends_on)
                     .group_by(&:first).transform_values { |l| l.map { |_, du, au| du..au } }
        end

        # Une ligne du tableau v1 (`transactions/_rangee.html.erb`), sans appel
        # par ligne : compte, source, sens, pièce rapprochée, et ce que le
        # porteur du jeton peut y modifier.
        def ligne_json(tx, clotures)
          fige = gel(tx)
          verrouille = clotures.fetch(tx.cash_account&.structure_id, []).any? { |r| r.cover?(tx.date) }
          doc = tx.reconciled_document
          cellules = FIELDS.reject { |c| fige && FROZEN_FIELDS.include?(c) }
          # Dans un exercice clôturé, seuls les champs libres bougent encore.
          cellules &= Transaction::FISCAL_FREE_ATTRIBUTES if verrouille
          TransactionResource.new(tx).to_h.merge(
            direction: tx.direction,
            source_kind: tx.cash_generated? ? "cash" : (tx.bank_ref.present? ? "bank" : "manual"),
            cash_account: tx.cash_account && { id: tx.cash_account.id, name: tx.cash_account.name, kind: tx.cash_account.kind },
            reconciled_document: doc && { type: tx.reconciled_document_type, id: doc.id, name: doc.try(:name), url: lien_piece(doc) },
            frozen: fige, fiscal_locked: verrouille,
            edit_fields: cellules,
            deletable: !tx.reconciled? && !tx.cash_generated? && !verrouille
          )
        end

        # Le lien de la pièce rapprochée, même cible que la v1 (et que la Caisse).
        def lien_piece(doc)
          routes = Rails.application.routes.url_helpers
          case doc
          when ::Expense then routes.edit_administratio_expense_path(doc)
          when ::Revenue then routes.edit_administratio_revenue_path(doc)
          when ::VatDeclaration then routes.administratio_tva_path(quarter: doc.period.key, structure_id: doc.structure_id)
          end
        end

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
