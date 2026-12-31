module Api
  module V1
    # v2 : l'écran Mouvements d'Administratif (le grand livre, `/app/administration/transactions`).
    # Les mouvements eux-mêmes, leurs onglets, leurs totaux, la cellule, la
    # saisie, Écarter et Remettre passent par l'API du grand livre
    # (`Api::V1::Administratio::TransactionsController`, #76) ; ce contrôleur
    # ne donne que ce qu'elle n'a pas : la coquille de l'écran (barre,
    # structure, exercice retenu comme en v1) et les colonnes de la personne,
    # puis, pour le tiroir, le journal du mouvement et sa suppression.
    #
    # Même garde que les autres écrans : le scope `administratio`
    # d'`Api::V1::Administratio::BaseController`, et rien hors du hub courant.
    class MyAdministrationTransactionsController < Administratio::BaseController
      include ::Administratio::ScreenV2

      TABLE = "transactions".freeze

      def index
        year = requested_fiscal_year
        columns = ::Administratio::ExpensesView.columns_json(::Administratio::TableColumns.for(Current.user, TABLE), TABLE)
        render json: { administration_transactions: framed(requested_structure, year).merge(columns: columns) }
      end

      # Ce que le tiroir montre en plus de la rangée : le journal et la
      # suppression, avec la raison d'un refus (comme `_piece_deletion` v1).
      def show
        tx = current_hub.transactions.find(params[:id])
        lock = tx.closed_fiscal_year
        refusal =
          if lock then "exercice_cloture"
          elsif tx.cash_generated? then "piece_especes"
          elsif tx.reconciled? then "rapprochee"
          end
        render json: { transaction: {
          id: tx.id,
          closed_fiscal_year: lock&.label,
          journal: ::Administratio::RecordJournal.rows(tx),
          deletion: { possible: refusal.nil?, reason_required: tx.deletion_reason_required?, refusal: refusal }
        } }
      end
    end
  end
end
