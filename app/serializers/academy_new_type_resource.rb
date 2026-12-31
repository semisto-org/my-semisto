# v2 : le formulaire « Nouveau type d'activité » (`GET /api/v1/my/academy/types/new`),
# ce que l'écran v1 `/academio/types/new` pré-remplit : un gabarit vide, la
# première couleur libre de la palette (deux types ne se confondent pas dans le
# planning), les formateur·rices proposables et les emails automatiques par
# défaut. Les mêmes champs que la fiche (`AcademyTypeResource`), sans ce qui
# n'existe qu'une fois le type créé (workflow, modèle de coûts, sessions).
#
# L'écran crée par `POST /api/v1/academio/types` (TrainingType::EDITABLE_ATTRIBUTES).
class AcademyNewTypeResource
  include Alba::Resource

  root_key :academy_type_new

  attribute(:name) { |_| "" }
  attribute(:description) { |_| "" }
  attribute(:notes) { |_| "" }
  attribute(:site_web) { |_| "" }
  attribute(:question) { |_| { text: "", required: false } }
  attribute(:experience) { |f| f.type.experience }
  attribute(:color) { |f| f.type.color }
  attribute(:colors) do |_|
    TrainingType::COLORS.map { |hex| { hex: hex, name: AcademyTypesResource.name_color(hex) } }
  end
  attribute(:rates) { |_| [] }
  attribute(:packs) { |_| [] }
  attribute(:trainers) { |_| [] }
  attribute(:offerable_trainers) { |f| f.proposable.map { |c| { id: c.id, name: c.display_name } } }
  attribute(:emails) do |f|
    TrainingType::EMAIL_KINDS.map do |kind|
      { key: kind, label: I18n.t("academio.types.emails.#{kind}"), active: f.type.email_enabled?(kind) }
    end
  end
  # `activity` : où mène la création, comme en v1 (`redirect_to
  # academio_activity_path(type)`), la page de l'activité du type (sa version
  # v2), d'où l'on organise sa première session ; `:id` y est remplacé par
  # celui du type créé.
  attribute(:links) { |_| { catalogue: "/app/academy/types", activity: AcademyTypesResource.page(":id") } }
end
