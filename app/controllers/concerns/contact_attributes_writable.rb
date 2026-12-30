# #1179 — CE QU'ON A LE DROIT D'ÉCRIRE SUR UN CONTACT, ÉCRIT UNE FOIS.
#
# La liste blanche des champs, la lecture des paramètres, la persistance des
# associations (étiquettes, organisations liées, création à la volée) et la
# liste des organisations rattachables ne dépendent PAS de la surface d'où part
# le geste : c'est la même fiche, qu'on la corrige depuis Contacto, depuis
# Adminland, depuis l'inscription d'une formation ou depuis la conception d'un
# projet. Recopier ces quatre choses dans un second contrôleur, c'est signer une
# divergence — le jour où un champ s'ajoute au formulaire, une des copies ne le
# prend pas et personne ne le voit.
#
# `ContactsManageable` inclut ce concern (rien ne change pour Contacto ni pour
# Adminland) ; `Projects::HolderContactsController` l'inclut aussi, et c'est
# tout ce qu'il lui faut pour écrire — il ne redéfinit ni `contact_params` ni
# `sync_associations!`, et un test l'épingle (ISC-1126).
module ContactAttributesWritable
  extend ActiveSupport::Concern

  # #1016 — les COORDONNÉES d'un contact : ce qu'un coordinateur de formation doit
  # pouvoir corriger depuis l'inscription, sans grant `contacto`. Sous-ensemble
  # nommé de la liste blanche complète ci-dessous, pour que les surfaces ne
  # divergent jamais (Participants::ContactsController le lit ici).
  COORDINATE_FIELDS = %i[first_name last_name email phone region].freeze
  # Liste blanche complète du formulaire contact (Contacto / Adminland, et depuis
  # #1179 la fiche du porteur ouverte depuis la conception d'un projet).
  # 2026-10-27 — l'adresse de facturation (rue, code postal, localité, pays) : une
  # facture Peppol l'exige pour le client.
  CONTACT_FIELDS = (COORDINATE_FIELDS + %i[kind organisation_name notes linkedin_url website_url vat_number
                                           internship_invited send_internship_invitation
                                           street postal_code city country]).freeze

  private

  def linkable_organisations
    current_hub.contacts.organisations.where.not(id: @contact.id).order(:organisation_name)
  end

  def contact_params
    params.require(:contact).permit(*CONTACT_FIELDS)
  end

  # Persist tags (find-or-create by name in hub) and organisation links (existing
  # ids + new names created on the fly). Strictly hub-scoped.
  def sync_associations!(contact)
    if params[:contact].key?(:tag_list)
      names = params[:contact][:tag_list].to_s.split(",").map(&:strip).reject(&:blank?).uniq
      contact.tags = names.map { |n| current_hub.tags.find_or_create_by!(name: n) }
    end

    return unless contact.person?
    return unless params[:contact].key?(:organisation_ids) || params.dig(:contact, :new_organisation_names).present?

    ids = Array(params.dig(:contact, :organisation_ids)).reject(&:blank?).map(&:to_i)
    orgs = current_hub.contacts.organisations.where(id: ids).to_a
    params.dig(:contact, :new_organisation_names).to_s.split(",").map(&:strip).reject(&:blank?).each do |name|
      orgs << current_hub.contacts.create!(kind: "organisation", organisation_name: name)
    end
    contact.linked_organisations = orgs
  end
end
