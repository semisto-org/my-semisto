module Api
  module V1
    # v2 : les Recettes d'Administratif en React (`/app/administration/revenues`),
    # dans le hub courant, sur le patron des Dépenses (`MyAdministrationController`) :
    # la liste, la fiche, le formulaire du tiroir, l'édition d'une cellule, la
    # suppression et le retrait d'un justificatif.
    #
    # Même garde que la lentille v1 : le scope `administratio`
    # d'`Api::V1::Administratio::BaseController` (jeton ∩ grant réel dans ce hub,
    # relu à chaque requête). Tout se cherche dans `current_hub.revenues` : une
    # recette d'un autre hub est un 404.
    class MyAdministrationRevenuesController < Administratio::BaseController
      include ::Administratio::ScreenV2

      # La liste filtrée (paramètres de l'écran v1), ses comptes, ses totaux,
      # les colonnes de la personne, et la coquille.
      def index
        year = requested_fiscal_year
        structure = requested_structure
        list = ::Administratio::RevenuesView.new(hub: current_hub, user: Current.user, structure: structure, year: year, params: params)
        render json: { administration_revenues: framed(structure, year).merge(list.as_json) }
      end

      def show
        render json: { revenue: record_sheet(find) }
      end

      # `id` : Modifier ; `duplicate` : sa copie ; rien : une recette neuve.
      def form
        revenue = current_hub.revenues.find(params[:id]) if params[:id].present?
        source = current_hub.revenues.find(params[:duplicate]) if params[:duplicate].present?
        # `from_transaction` : une pièce neuve préremplie d'un mouvement du hub (un mouvement d'ailleurs est ignoré).
        # Un mouvement que l'écran ne rapprocherait pas est refusé (422 nommé), pas prérempli.
        transaction, refuse = transaction_to_prefill("in") unless revenue || source
        return if refuse
        render json: { form: ::Administratio::RevenueForm.new(hub: current_hub, revenue: revenue, source: source, transaction: transaction).as_json }
      end

      # Les champs du formulaire v1 (`amount_euros` saisi HT ou TTC selon
      # `vat_included`), les justificatifs en multipart (`documents[]`) ou par
      # `signed_id`.
      def create
        documents = record_documents_param
        revenue = current_hub.revenues.new(revenue_params)
        documents.each { |file| revenue.documents.attach(file) }
        revenue.save!
        render json: { revenue: record_sheet(revenue) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      def update
        revenue = find
        documents = record_documents_param
        revenue.update!(revenue_params(revenue))
        documents.each { |file| revenue.documents.attach(file) }
        render json: { revenue: record_sheet(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # Même garde que la v1 : refusée si la recette est rapprochée ou facturée,
      # motif (`reason`) exigé si elle est numérotée, refusée dans un exercice clôturé.
      def destroy
        revenue = find
        revenue.deletion_reason = params[:reason]
        revenue.destroy!
        head :no_content
      rescue ActiveRecord::RecordNotDestroyed => e
        render_undeletable(e.record)
      end

      # Retirer UN justificatif : il quitte la pièce, le fichier reste conservé
      # et lisible depuis le journal.
      def remove_receipt
        revenue = find
        revenue.remove_document!(params[:attachment_id])
        render json: { revenue: record_sheet(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # L'édition en ligne d'UNE cellule (v1 `PATCH /administratio/revenues/:id/champ`) :
      # la même liste blanche, le même geste (`Administratio::RecordField`).
      def field
        revenue = find
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless FIELDS.include?(field)
        ::Administratio::RecordField.new(revenue, hub: current_hub, targets: allocation_targets).apply_all!(field, params[:value])
        render json: { row: ::Administratio::RevenuesView.single_row(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record, field: field)
      end

      private

      # La liste blanche de la v1 (`Administratio::RevenuesController#inline_fields`).
      FIELDS = %w[category status received_at pole_id contact_id date name
                  amount_excl_vat total_incl_vat vat_rate project_id payment_method].freeze

      def find = current_hub.revenues.find(params[:id])

      def record_sheet(revenue) = ::Administratio::RevenueRecord.new(revenue).as_json

      # Les champs du formulaire v1 (`Administratio::RevenuesController#revenue_params`).
      # Un client, une structure ou un pôle d'un autre hub ne s'accroche à rien : 404.
      def revenue_params(revenue = nil)
        attrs = params.permit(
          :name, :contact_id, :pole_id, :structure_id, :amount_excl_vat_euros, :amount_euros, :vat_included, :vat_rate,
          :category, :legal_rubric, :status, :contribution_euros, :payment_method, :date, :received_at, :notes, :notes_html,
          :registration_income,
          lines_attributes: %i[id label amount_euros vat_rate _destroy],
          allocations_attributes: %i[id project_id amount_euros note _destroy]
        ).to_h
        current_hub.contacts.find(attrs["contact_id"]) if attrs["contact_id"].present?
        current_hub.structures.find(attrs["structure_id"]) if attrs["structure_id"].present?
        current_hub.poles.find(attrs["pole_id"]) if attrs["pole_id"].present?
        allocation_targets.resolve!(attrs["allocations_attributes"])
        notes_as_html!(attrs, revenue)
        attrs
      end
    end
  end
end
