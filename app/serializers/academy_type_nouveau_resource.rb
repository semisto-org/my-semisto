# v2 : le formulaire « Nouveau type d'activité » (`GET /api/v1/my/academy/types/new`),
# ce que l'écran v1 `/academio/types/new` pré-remplit : un gabarit vide, la
# première couleur libre de la palette (deux types ne se confondent pas dans le
# planning), les formateur·rices proposables et les emails automatiques par
# défaut. Les mêmes champs que la fiche (`AcademyTypeResource`), sans ce qui
# n'existe qu'une fois le type créé (workflow, modèle de coûts, sessions).
#
# L'écran crée par `POST /api/v1/academio/types` (TrainingType::EDITABLE_ATTRIBUTES).
class AcademyTypeNouveauResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_type_nouveau

  attribute(:nom) { |_| "" }
  attribute(:description) { |_| "" }
  attribute(:notes) { |_| "" }
  attribute(:site_web) { |_| "" }
  attribute(:question) { |_| { texte: "", obligatoire: false } }
  attribute(:experience) { |f| f.type.experience }
  attribute(:couleur) { |f| f.type.color }
  attribute(:couleurs) do |_|
    TrainingType::COLORS.map { |hex| { hex: hex, nom: AcademyTypesResource.couleur_nom(hex) } }
  end
  attribute(:tarifs) { |_| [] }
  attribute(:packs) { |_| [] }
  attribute(:formateurs) { |_| [] }
  attribute(:formateurs_proposables) { |f| f.proposables.map { |c| { id: c.id, nom: c.display_name } } }
  attribute(:emails) do |f|
    TrainingType::EMAIL_KINDS.map do |kind|
      { cle: kind, libelle: I18n.t("academio.types.emails.#{kind}"), actif: f.type.email_enabled?(kind) }
    end
  end
  # `activite` : où mène la création, comme en v1 (`redirect_to
  # academio_activity_path(type)`), la page v1 de l'activité du type, d'où l'on
  # organise sa première session ; `:id` y est remplacé par celui du type créé.
  attribute(:liens) { |_| { catalogue: "/app/academy/types", activite: CHEMINS.academio_activity_path(":id") } }
end
