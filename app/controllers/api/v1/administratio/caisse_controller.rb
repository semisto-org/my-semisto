module Api
  module V1
    module Administratio
      # Administratif › Caisse, en API : jumeau de `::Administratio::CaisseController`.
      # Une caisse PAR structure (#405), le compte `cash` créé à la demande comme
      # à l'écran (`CashAccount.caisse_for`). Elle rend la carte de solde (solde
      # courant, total des entrées et des sorties, toutes périodes) et les
      # mouvements de l'exercice demandé, avec les totaux de l'exercice.
      #
      # Tout est en cents, sommé en base comme l'écran (`sum(:amount_cents)`) :
      # aucun calcul en virgule flottante. La saisie, la correction et la
      # suppression d'un mouvement passent par `/administratio/transactions`
      # (`cash_account_id` = la caisse), avec les gardes du modèle : verrou
      # d'exercice (`FiscalYearGuarded`), mouvement rapproché ou né d'une pièce.
      class CaisseController < BaseController
        # Les mouvements de l'exercice se chargent en entier (le tableau v2 est
        # sans pagination) ; au-delà, `capped` le dit. Les totaux portent sur tout.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs

        # GET /administratio/cash[?structure_id=&year=]
        def show
          structure = params[:structure_id].present? ? current_hub.structures.find(params[:structure_id]) : ::Structure.default_for(current_hub)
          cash_register = ::CashAccount.caisse_for(current_hub, structure: structure)
          all = cash_register.transactions
          period = periode_de(structure)
          transactions = period ? all.where(date: period) : all
          total = transactions.count
          closings = current_hub.fiscal_years.closed.where(structure_id: cash_register.structure_id).map(&:range)

          render json: { cash: {
            id: cash_register.id, name: cash_register.name, structure_id: cash_register.structure_id,
            balance_cents: all.sum(:amount_cents),
            total_in_cents: all.credits.sum(:amount_cents), total_out_cents: all.debits.sum(:amount_cents).abs,
            year: annee, period: period && { from: period.first, to: period.last },
            period_totals: { count: total, in_cents: transactions.credits.sum(:amount_cents),
                             out_cents: transactions.debits.sum(:amount_cents).abs, net_cents: transactions.sum(:amount_cents) },
            cap: plafond, capped: total > plafond,
            movements: transactions.recent.includes(:cash_account, :reconciled_document).limit(plafond).map { |tx| mouvement_json(tx, closings) }
          } }
        end

        private

        def annee
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        # L'exercice comme à l'écran (`Administratio::Exercice#exercice_periode`) :
        # celui de la structure qui commence cette année-là, sinon l'année
        # civile. Sans `year` : toutes les dates.
        def periode_de(structure)
          return nil unless annee

          own = current_hub.fiscal_years.where(structure_id: structure&.id).where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
          own ? own.range : Date.new(annee).all_year
        end

        def mouvement_json(tx, closings)
          TransactionResource.new(tx).to_h.merge(
            direction: tx.direction,
            # Ce que l'écran refuse de changer : la date, le compte et le montant
            # d'un mouvement venu de la banque ou né d'une pièce payée en espèces.
            frozen: (if tx.cash_generated? then "cash_piece" elsif tx.bank_ref.present? then "bank" end),
            # Dans un exercice clôturé, plus rien ne bouge (hors champs libres).
            fiscal_locked: (locked = closings.any? { |r| r.cover?(tx.date) }),
            # Un exercice clôturé refuse aussi la suppression.
            deletable: !locked && !tx.reconciled? && !tx.cash_generated?,
            # Le badge « Rapproché · nom » de la v1 et sa cible : la fiche de la
            # pièce, ou le trimestre TVA d'une déclaration. Le nom n'est pas
            # tronqué ici : c'est à l'écran de le faire.
            reconciled_document: piece_rapprochee(tx)
          )
        end

        def piece_rapprochee(tx)
          doc = tx.reconciled_document
          return nil unless doc

          { type: tx.reconciled_document_type, id: doc.id, name: doc.try(:name), url: lien_piece(doc) }
        end

        # Les cibles du badge v1 (`transactions/_movements.html.erb`,
        # `AdministratioRapprochementHelper#rapprochement_lien_piece`).
        def lien_piece(doc)
          ::Administratio::LiensReact.piece_rapprochee(doc)
        end
      end
    end
  end
end
