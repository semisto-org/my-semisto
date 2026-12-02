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
          caisse = ::CashAccount.caisse_for(current_hub, structure: structure)
          tous = caisse.transactions
          periode = periode_de(structure)
          mouvements = periode ? tous.where(date: periode) : tous
          total = mouvements.count
          clotures = current_hub.fiscal_years.closed.where(structure_id: caisse.structure_id).map(&:range)

          render json: { cash: {
            id: caisse.id, name: caisse.name, structure_id: caisse.structure_id,
            balance_cents: tous.sum(:amount_cents),
            total_in_cents: tous.credits.sum(:amount_cents), total_out_cents: tous.debits.sum(:amount_cents).abs,
            year: annee, period: periode && { from: periode.first, to: periode.last },
            period_totals: { count: total, in_cents: mouvements.credits.sum(:amount_cents),
                             out_cents: mouvements.debits.sum(:amount_cents).abs, net_cents: mouvements.sum(:amount_cents) },
            cap: plafond, capped: total > plafond,
            movements: mouvements.recent.includes(:cash_account).limit(plafond).map { |tx| mouvement_json(tx, clotures) }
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

          propre = current_hub.fiscal_years.where(structure_id: structure&.id).where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
          propre ? propre.range : Date.new(annee).all_year
        end

        def mouvement_json(tx, clotures)
          TransactionResource.new(tx).to_h.merge(
            direction: tx.direction,
            # Ce que l'écran refuse de changer : la date, le compte et le montant
            # d'un mouvement venu de la banque ou né d'une pièce payée en espèces.
            frozen: (if tx.cash_generated? then "cash_piece" elsif tx.bank_ref.present? then "bank" end),
            # Dans un exercice clôturé, plus rien ne bouge (hors champs libres).
            fiscal_locked: clotures.any? { |r| r.cover?(tx.date) },
            deletable: !tx.reconciled? && !tx.cash_generated?
          )
        end
      end
    end
  end
end
