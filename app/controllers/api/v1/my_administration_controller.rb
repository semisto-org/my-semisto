module Api
  module V1
    # v2 : l'Administratif en React (`/app/administration`), dans le hub courant.
    #
    # La garde est celle de la lentille v1 (`Administratio::BaseController`,
    # `InterfaceController` → `User#granted?("administratio")`) : le scope
    # `administratio` d'`Api::V1::Administratio::BaseController`, soit le jeton ∩
    # le grant réel de la personne DANS ce hub, relu à chaque requête. Sans lui :
    # 403 `insufficient_scope`, et l'écran n'offre pas l'entrée.
    class MyAdministrationController < Administratio::BaseController
      include ::Administratio::ScreenV2

      # La fiche de facturation (destination Peppol / e-mail d'une facture) se
      # corrige par l'écran seulement, et jamais en prise d'identité.
      before_action :require_screen_access!, only: :edit_supplier
      before_action :refuse_impersonating!, only: :edit_supplier

      # Chaque n° valable part au registre (VIES, Recommand) : au-delà de 30
      # recherches par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: :vat_register, store: VatLookup::Cadence, name: "tva",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      # GET /my/administration/vat-registry?number=… : `VatLookupsController#show`
      # lu avec la seule lentille administratio (la fiche client d'une facture
      # n'ouvre pas la lentille Contacts). Même réponse que
      # `/my/academy/contacts/vat` : VIES pour le nom et l'adresse du siège,
      # Recommand pour Peppol. Données publiques, en lecture seule, mises en
      # cache une journée (`VatLookup`) ; rien du hub n'y entre. Un numéro mal
      # formé est un 422 `invalid_vat_number`.
      def vat_register
        data = VatLookup.call(params[:number])
        return render_error("invalid_vat_number", :unprocessable_content) unless data

        render json: { vat_lookup: data }
      end

      # L'accueil : indicateurs, argent en suspens, « À traiter », échéances,
      # pièces récentes, et la coquille (barre, structures, exercices).
      def accueil
        view = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: requested_structure,
                                              year: requested_fiscal_year, period_key: params[:period])
        render json: { administration_home: view.as_json }
      end

      # Les dépenses : la liste filtrée (paramètres de l'écran v1), ses comptes,
      # ses totaux, les colonnes de la personne, et la coquille.
      def expenses
        year = requested_fiscal_year
        structure = requested_structure
        list = ::Administratio::ExpensesView.new(hub: current_hub, user: Current.user, structure: structure, year: year, params: params)
        render json: { administration_expenses: framed(structure, year).merge(list.as_json) }
      end

      # Les frais kilométriques : les notes que la personne voit sur l'exercice,
      # les onglets de statut, les colonnes de la personne, et la coquille. La
      # fiche et les gestes passent par /administratio/mileage_claims (#72).
      def mileage
        home = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: requested_structure, year: requested_fiscal_year)
        list = ::Administratio::MileageView.new(hub: current_hub, user: Current.user, period: home.fiscal_year_period, params: params)
        render json: { administration_mileage: home.framed.merge(list.as_json) }
      end

      # La fiche d'une dépense de ce hub (404 sinon), pour le tiroir.
      def expense
        expense = current_hub.expenses.includes(:poles, :lines, :supplier_contact, :structure).find(params[:id])
        render json: { expense: ::Administratio::ExpenseRecord.new(expense).as_json }
      end

      # Les fournisseurs : le répertoire filtré (paramètres de l'écran v1), ses
      # totaux, les colonnes de la personne, et la coquille. La période est
      # l'exercice choisi (celui de la structure s'il a le sien).
      def suppliers
        home = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: requested_structure, year: requested_fiscal_year)
        list = ::Administratio::SuppliersView.new(hub: current_hub, user: Current.user, structure: home.structure,
                                                    period: home.fiscal_year_period, params: params)
        render json: { administration_suppliers: home.framed.merge(list.as_json) }
      end

      # La fiche d'un fournisseur pour le tiroir : un contact du hub (404 sinon)…
      def supplier
        supplier_record(contact: current_hub.contacts.find(params[:id]))
      end

      # …ou un nom tapé ; un nom qui désigne un seul contact rend sa fiche.
      def supplier_by_name
        name = params[:name].to_s.squish
        return render_error("name_required", :unprocessable_content) if name.blank?
        contact = AdministratioSupplier.contact_named(current_hub, name)
        contact ? supplier_record(contact: contact) : supplier_record(name: name)
      end

      # Modifier la fiche de facturation d'un contact du hub (404 sinon), comme
      # la v1 (`Administratio::SuppliersController#update` et la cellule
      # `field`) : seuls les champs de la fiche de facturation
      # (`InvoiceBuyersController::FIELDS`) s'écrivent, un autre est ignoré ;
      # mêmes validations et même normalisation du n° de TVA. Un contact ne
      # porte pas de date de pièce : aucun exercice ne le verrouille. Rend la
      # fiche du tiroir ; refusé, 422 `invalid` avec les messages par champ.
      def edit_supplier
        contact = current_hub.contacts.find(params[:id])
        attrs = params.require(:contact).permit(*::Administratio::SuppliersController::CONTACT_FIELDS).to_h
        attrs.transform_values! { |v| v.is_a?(String) ? v.strip : v }
        contact.update!(attrs)
        supplier_record(contact: contact)
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # Le formulaire du tiroir : les valeurs de la pièce (`id` : Modifier ;
      # `duplicate` : sa copie ; rien : une pièce neuve) et les listes proposées,
      # que les cellules éditables du tableau reprennent aussi.
      def expense_form
        expense = current_hub.expenses.find(params[:id]) if params[:id].present?
        source = current_hub.expenses.find(params[:duplicate]) if params[:duplicate].present?
        # `from_transaction` : une pièce neuve préremplie d'un mouvement du hub (un mouvement d'ailleurs est ignoré).
        # Un mouvement que l'écran ne rapprocherait pas est refusé (422 nommé), pas prérempli.
        transaction, refuse = transaction_to_prefill("out") unless expense || source
        return if refuse
        render json: { form: ::Administratio::ExpenseForm.new(hub: current_hub, expense: expense, source: source, transaction: transaction).as_json }
      end

      # Nouvelle dépense, ou copie d'une autre : les champs du formulaire v1
      # (`amount_euros` saisi HT ou TTC selon `vat_included`), les justificatifs
      # en multipart (`documents[]`) ou par `signed_id`.
      def create_expense
        documents = record_documents_param
        expense = current_hub.expenses.new(expense_params)
        documents.each { |file| expense.documents.attach(file) }
        expense.save!
        render json: { expense: record_sheet(expense) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      def edit_expense
        expense = current_hub.expenses.find(params[:id])
        documents = record_documents_param
        expense.update!(expense_params(expense))
        documents.each { |file| expense.documents.attach(file) }
        render json: { expense: record_sheet(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # Même garde que la v1 : refusée si la pièce est rapprochée, motif
      # (`reason`) exigé si elle est numérotée, refusée dans un exercice clôturé.
      def delete_expense
        expense = current_hub.expenses.find(params[:id])
        expense.deletion_reason = params[:reason]
        expense.destroy!
        head :no_content
      rescue ActiveRecord::RecordNotDestroyed => e
        render_undeletable(e.record)
      end

      # Retirer UN justificatif : il quitte la pièce, le fichier reste conservé
      # et lisible depuis le journal.
      def remove_receipt
        expense = current_hub.expenses.find(params[:id])
        expense.remove_document!(params[:attachment_id])
        render json: { expense: record_sheet(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # L'édition en ligne d'UNE cellule (v1 `PATCH /administratio/expenses/:id/champ`) :
      # la même liste blanche, le même geste (`Administratio::RecordField`).
      # Rend la rangée à jour ; refusée, 422 avec le message du champ.
      def expense_field
        expense = current_hub.expenses.find(params[:id])
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless EXPENSE_FIELDS.include?(field)
        ::Administratio::RecordField.new(expense, hub: current_hub, targets: allocation_targets).apply_all!(field, params[:value])
        render json: { row: ::Administratio::ExpensesView.single_row(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record, field: field)
      end

      # La Caisse (v1 `Administratio::CashController#show`) : UNE structure à la
      # fois (celle demandée, sinon la structure par défaut du hub ; jamais
      # « toutes »), sa caisse créée à la demande comme en v1, le solde sur
      # toutes les dates, les mouvements de l'exercice. La saisie, la cellule et
      # la suppression passent par `/administratio/transactions`.
      def cash_register
        structure = requested_structure || ::Structure.default_for(current_hub)
        home = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: structure, year: requested_fiscal_year)
        view = ::Administratio::CashRegisterView.new(hub: current_hub, user: Current.user, structure: structure, period: home.fiscal_year_period)
        render json: { administration_cash_register: home.framed.merge(view.as_json) }
      end

      # Les colonnes d'un tableau, choisies par personne (comme
      # `Administratio::TableColumnsController`) : PATCH order[] et hidden[],
      # DELETE pour revenir aux colonnes par défaut.
      def columns
        table = params[:table].to_s
        return render_error("not_found", :not_found) unless ::Administratio::TableColumns::TABLES.key?(table)
        columns =
          if request.delete?
            ::Administratio::TableColumns.reset!(Current.user, table)
            ::Administratio::TableColumns.new(table)
          else
            ::Administratio::TableColumns.save!(Current.user, table, order: Array(params[:order]).map(&:to_s), hidden: Array(params[:hidden]).map(&:to_s))
          end
        render json: { columns: ::Administratio::ExpensesView.columns_json(columns, table) }
      end

      private

      def require_screen_access! = require_screen!

      def refuse_impersonating!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("administratio.sales_invoices.impersonation_refused"))
      end

      # La liste blanche de la v1 (`Administratio::ExpensesController#inline_fields`).
      EXPENSE_FIELDS = %w[category status payment_date pole_ids supplier_contact_id invoice_date name
                          amount_excl_vat total_incl_vat vat_rate project_id payment_type].freeze

      def record_sheet(expense) = ::Administratio::ExpenseRecord.new(expense).as_json

      # Les champs du formulaire v1 (`Administratio::ExpensesController#expense_params`).
      # Un identifiant d'un autre hub ne s'accroche à rien : 404.
      def expense_params(expense = nil)
        attrs = params.permit(
          :name, :supplier, :supplier_contact_id, :structure_id, :amount_euros, :vat_included, :vat_rate,
          :billing_zone, :expense_type, :category, :status, :payment_type,
          :invoice_date, :payment_date, :reimbursed, :eu_vat_rate, :supply_nature, :notes, :notes_html,
          pole_ids: [],
          lines_attributes: %i[id label amount_euros vat_rate _destroy],
          allocations_attributes: %i[id project_id amount_euros note budget_line_id budget_line_settled _destroy]
        ).to_h
        current_hub.contacts.find(attrs["supplier_contact_id"]) if attrs["supplier_contact_id"].present?
        current_hub.structures.find(attrs["structure_id"]) if attrs["structure_id"].present?
        attrs["pole_ids"] = current_hub.poles.where(id: attrs["pole_ids"].compact_blank).pluck(:id) if attrs.key?("pole_ids")
        allocation_targets.resolve!(attrs["allocations_attributes"])
        notes_as_html!(attrs, expense)
        attrs
      end

      def supplier_record(contact: nil, name: nil)
        home = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: requested_structure, year: requested_fiscal_year)
        f = AdministratioSupplier.new(current_hub, contact: contact, name: name, structure: home.structure,
                                         year: home.year, period: home.fiscal_year_period)
        render json: { supplier: ::Administratio::SupplierRecord.new(f).as_json }
      end
    end
  end
end
