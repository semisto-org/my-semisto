module Administratio
  # #390 — recherche de contact (typeahead) et création à la volée depuis les
  # formulaires dépense/recette. Surface JSON minimale, grant-gated `administratio`
  # et hub-scopée via `current_hub.contacts` — aucun contact d'un autre hub ne peut
  # sortir d'ici (ISC-204).
  #
  # La création réutilise le chemin de création normal (`current_hub.contacts`) :
  # le Contact est un recordable, son Recording est posé par `after_create` du
  # modèle. Aucun modèle ni chemin parallèle.
  class ContactSearchesController < Administratio::BaseController
    LIMIT = 20
    MIN_QUERY = 2

    def index
      query = params[:q].to_s.strip
      contacts = query.length >= MIN_QUERY ? search_scope(query).limit(LIMIT) : Contact.none
      render json: { contacts: contacts.map { |c| serialize(c) } }
    end

    def create
      label = params[:label].to_s.strip
      return render json: { error: "blank" }, status: :unprocessable_entity if label.blank?

      # Une saisie libre depuis un formulaire de facture désigne presque toujours une
      # ORGANISATION (fournisseur, client). Le contact reste éditable dans Contacto.
      # L'acheteur d'une vente du comptoir est une PERSONNE (`kind=person`) :
      # « Prénom Nom », même découpe que `Contact.trouver_ou_creer_personne!`.
      contact = if params[:kind] == "person"
        first_name, last_name = label.squish.split(" ", 2)
        current_hub.contacts.create!(kind: "person", first_name: first_name, last_name: last_name)
      else
        current_hub.contacts.create!(kind: "organisation", organisation_name: label)
      end
      render json: { contact: serialize(contact) }, status: :created
    end

    private

    # #1174 — la recherche et l'ordre vivent au MODÈLE (`Contact.recherche`,
    # `tries_par_nom_affiche`), partagés avec le typeahead du porteur de projet : deux
    # définitions divergentes, ce sont deux listes différentes pour la même frappe.
    def search_scope(query)
      current_hub.contacts.recherche(query).tries_par_nom_affiche
    end

    def serialize(contact)
      { id: contact.id, label: contact.display_name.to_s, kind: contact.kind }
    end
  end
end
