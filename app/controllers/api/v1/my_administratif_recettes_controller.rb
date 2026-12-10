module Api
  module V1
    # v2 : les Recettes d'Administratif en React (`/app/administratif/recettes`),
    # dans le hub courant, sur le patron des Dépenses (`MyAdministratifController`) :
    # la liste, la fiche, le formulaire du tiroir, l'édition d'une cellule, la
    # suppression et le retrait d'un justificatif.
    #
    # Même garde que la lentille v1 : le scope `administratio`
    # d'`Api::V1::Administratio::BaseController` (jeton ∩ grant réel dans ce hub,
    # relu à chaque requête). Tout se cherche dans `current_hub.revenues` : une
    # recette d'un autre hub est un 404.
    class MyAdministratifRecettesController < Administratio::BaseController
      include ::Administratio::EcranV2

      # La liste filtrée (paramètres de l'écran v1), ses comptes, ses totaux,
      # les colonnes de la personne, et la coquille.
      def index
        annee = exercice_demande
        structure = structure_demandee
        liste = ::Administratio::RecettesVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee, params: params)
        render json: { administratif_recettes: cadre(structure, annee).merge(liste.as_json) }
      end

      def show
        render json: { recette: fiche(trouver) }
      end

      # `id` : Modifier ; `dupliquer` : sa copie ; rien : une recette neuve.
      def formulaire
        revenue = current_hub.revenues.find(params[:id]) if params[:id].present?
        source = current_hub.revenues.find(params[:dupliquer]) if params[:dupliquer].present?
        # `from_transaction` : une pièce neuve préremplie d'un mouvement du hub (un mouvement d'ailleurs est ignoré).
        # Un mouvement que l'écran ne rapprocherait pas est refusé (422 nommé), pas prérempli.
        mouvement, refuse = mouvement_a_preremplir("in") unless revenue || source
        return if refuse
        render json: { formulaire: ::Administratio::RecetteFormulaire.new(hub: current_hub, revenue: revenue, source: source, transaction: mouvement).as_json }
      end

      # Les champs du formulaire v1 (`amount_euros` saisi HT ou TTC selon
      # `vat_included`), les justificatifs en multipart (`documents[]`) ou par
      # `signed_id`.
      def create
        documents = piece_documents_param
        revenue = current_hub.revenues.new(recette_params)
        documents.each { |file| revenue.documents.attach(file) }
        revenue.save!
        render json: { recette: fiche(revenue) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      def update
        revenue = trouver
        documents = piece_documents_param
        revenue.update!(recette_params)
        documents.each { |file| revenue.documents.attach(file) }
        render json: { recette: fiche(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # Même garde que la v1 : refusée si la recette est rapprochée ou facturée,
      # motif (`reason`) exigé si elle est numérotée, refusée dans un exercice clôturé.
      def destroy
        revenue = trouver
        revenue.deletion_reason = params[:reason]
        revenue.destroy!
        head :no_content
      rescue ActiveRecord::RecordNotDestroyed => e
        render_undeletable(e.record)
      end

      # Retirer UN justificatif : il quitte la pièce, le fichier reste conservé
      # et lisible depuis le journal.
      def retirer_justificatif
        revenue = trouver
        revenue.remove_document!(params[:attachment_id])
        render json: { recette: fiche(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # L'édition en ligne d'UNE cellule (v1 `PATCH /administratio/revenues/:id/champ`) :
      # la même liste blanche, le même geste (`Administratio::ChampDePiece`).
      def champ
        revenue = trouver
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS.include?(field)
        ::Administratio::ChampDePiece.new(revenue, hub: current_hub).appliquer!(field, params[:value])
        render json: { ligne: ::Administratio::RecettesVue.ligne_seule(revenue.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record, field: field)
      end

      private

      # La liste blanche de la v1 (`Administratio::RevenuesController#champs_en_ligne`).
      CHAMPS = %w[category status received_at pole_id contact_id date name
                  amount_excl_vat total_incl_vat vat_rate project_id payment_method].freeze

      def trouver = current_hub.revenues.find(params[:id])

      def fiche(revenue) = ::Administratio::RecetteFiche.new(revenue).as_json

      # Les champs du formulaire v1 (`Administratio::RevenuesController#revenue_params`).
      # Un client, une structure ou un pôle d'un autre hub ne s'accroche à rien : 404.
      def recette_params
        attrs = params.permit(
          :name, :contact_id, :pole_id, :structure_id, :amount_excl_vat_euros, :amount_euros, :vat_included, :vat_rate,
          :category, :legal_rubric, :status, :contribution_euros, :payment_method, :date, :received_at, :notes,
          :registration_income,
          lines_attributes: %i[id label amount_euros vat_rate _destroy],
          allocations_attributes: %i[id project_id amount_euros note _destroy]
        ).to_h
        current_hub.contacts.find(attrs["contact_id"]) if attrs["contact_id"].present?
        current_hub.structures.find(attrs["structure_id"]) if attrs["structure_id"].present?
        current_hub.poles.find(attrs["pole_id"]) if attrs["pole_id"].present?
        attrs["notes"] = texte_en_html(attrs["notes"]) if attrs.key?("notes")
        attrs
      end
    end
  end
end
