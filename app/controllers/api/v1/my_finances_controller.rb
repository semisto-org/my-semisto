module Api
  module V1
    # v2 (F1b) : la lentille Finances en React (`/app/finances`), dans le hub
    # courant. La garde est celle de la v1 (`Financio::BaseController`, grant
    # `financio`) : le scope `financio`, soit le jeton ∩ le grant réel de la
    # personne DANS ce hub, relu à chaque requête. Sans lui : 403
    # `insufficient_scope`. Tout est en lecture. La structure se choisit par
    # `structure_id` (un id du hub, ou "all") ; une structure d'un autre hub ne
    # sélectionne rien d'autre que la structure par défaut du hub.
    class MyFinancesController < Financio::BaseController
      # GET /my/finances/overview?structure_id=&year=
      def overview
        page = ::Financio::OverviewPage.new(hub: current_hub, structure_id: params[:structure_id], year: params[:year])
        render json: { finances_overview: page.as_json }
      end

      # GET /my/finances/treasury?structure_id= (F2)
      def treasury
        page = ::Financio::TreasuryPage.new(hub: current_hub, structure_id: params[:structure_id], user: Current.user)
        render json: { finances_treasury: page.as_json }
      end

      # GET /my/finances/ledger?structure_id=&period= (F3)
      def ledger
        page = ::Financio::LedgerPage.new(hub: current_hub, structure_id: params[:structure_id], period: params[:period])
        render json: { finances_ledger: page.as_json }
      end

      # GET /my/finances/records?structure_id=&period=&kind=&category=&pole=&common=&page= (F3)
      def records
        page = ::Financio::RecordsPage.new(hub: current_hub, structure_id: params[:structure_id], period: params[:period], kind: params[:kind],
                                          category: params[:category], pole: params[:pole], common: params[:common], page: params[:page])
        render json: { finances_records: page.as_json }
      end

      # GET /my/finances/poles?structure_id=&period= (F4)
      def poles
        page = ::Financio::PolesPage.new(hub: current_hub, structure_id: params[:structure_id], period: params[:period])
        render json: { finances_poles: page.as_json }
      end

      # GET /my/finances/semos (F5) : tout le hub, les Semos n'ont pas de structure.
      def semos
        page = ::Financio::SemosPage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_semos: page.as_json }
      end

      # GET /my/finances/decide?structure_id= (F6) : « Décider ensemble ».
      def decide
        page = ::Financio::DecidePage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_decide: page.as_json }
      end

      # GET /my/finances/unit_costs?structure_id= (F6) : « Coûts et budget ».
      def unit_costs
        page = ::Financio::UnitCostsPage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_unit_costs: page.as_json }
      end

      # GET /my/finances/mileage?structure_id=&period= (F7) : « Nos kilomètres ».
      def mileage
        page = ::Financio::MileagePage.new(hub: current_hub, structure_id: params[:structure_id], period: params[:period])
        render json: { finances_mileage: page.as_json }
      end

      # GET /my/finances/method?structure_id= (F7) : « Comment lire ces chiffres ».
      # (`method` est une méthode de tout objet Ruby : l'action s'appelle autrement.)
      def method_page
        page = ::Financio::MethodPage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_method: page.as_json }
      end

      # GET /my/finances/planned_expense_form?structure_id= (F2) : ce que le
      # formulaire « Signaler une dépense prévue » propose. L'envoi passe par
      # POST /financio/planned_expenses.
      def planned_expense_form
        page = ::Financio::PlannedExpenseFormPage.new(hub: current_hub, structure_id: params[:structure_id])
        render json: { finances_planned_expense_form: page.as_json }
      end
    end
  end
end
