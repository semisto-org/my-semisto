# v2 : l'onglet « Documents » de l'Academy (`GET /api/v1/my/academy/documents`).
# Il ne dit que OÙ sont les documents : le projet du pôle Academy et la racine
# de son coffre. Le coffre lui-même se lit par les portes de l'onglet Documents
# d'un projet v2 (`/vaults/:id`), sous le même contrôle d'accès.
class AcademyDocumentsResource
  include Alba::Resource

  root_key :academy_documents

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:projet) { |h| h[:projet] && h[:absence] != :no_access ? { id: h[:projet].id, nom: h[:projet].name } : nil }
  attribute(:racine_id) { |h| h[:racine_id] }
  attribute(:dossier_formateurs_id) { |h| h[:dossier_formateurs_id] }
  # Vrai si la personne peut écrire dans le projet du coffre : c'est elle qui fait naître le dossier des formateur·rices
  # à l'ouverture de l'onglet (POST /my/academy/documents/dossier_formateurs), comme la page v1.
  attribute(:peut_ecrire) { |h| h[:peut_ecrire] == true }
  attribute(:absence) do |h|
    next nil unless h[:absence]

    projet = h[:projet]&.name
    {
      cle: h[:absence].to_s,
      titre: I18n.t("academio.documents.absent.#{h[:absence]}", projet: projet),
      texte: I18n.t("academio.documents.absent.#{h[:absence]}_body")
    }
  end
  attribute(:avis_formateurs) { |_| I18n.t("academio.documents.trainer_folder_notice") }
end
