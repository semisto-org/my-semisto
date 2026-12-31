# v2 : la page d'une activité du catalogue (`GET /api/v1/my/academy/types/:id/sessions`),
# ce que montre l'écran v1 `/academio/activities/:id`
# (`Academio::ActivitiesController#show`) :
#   • l'en-tête : la couleur, le nom, la description sans balises, la page sur
#     le site, la fiche, le workflow, le modèle de coûts et son prix TVAC ;
#   • « Organiser une session », qui ouvre « Ajouter une activité » sur ce type ;
#   • ses sessions, à venir puis passées, dans la forme de l'accueil
#     (`AcademyActivitiesResource.session`) ;
#   • ses cinq prochaines séances et les notes de l'équipe.
class AcademyTypeSessionsResource
  include Alba::Resource


  root_key :academy_type_sessions

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs }

  attribute :type do |p|
    t = p.type
    {
      id: t.id,
      name: t.name,
      color: t.color,
      # Des descriptions importées de l'ancienne app contiennent du HTML (v1 : strip_tags).
      description: ActionController::Base.helpers.strip_tags(t.description.to_s).squish,
      site_web: UrlWeb.sure(t.website_url), # un lien seulement vers une adresse http(s)
      notes_html: self.class.notes(t.notes),
      steps: p.steps
    }
  end

  # Le prix TVAC du modèle de coûts, quand le type en a un (v1 : `cost_model.present?`).
  attribute :cost_model do |p|
    { price_cents: (PriceEstimate.for_type(p.type).price_incl_vat_cents if p.type.cost_model.present?) }
  end

  attribute :links do |p|
    t = p.type
    {
      catalogue: "/app/academy/types",
      record_sheet: "/app/academy/types/#{t.id}",
      workflow: "/app/academy/types/#{t.id}/workflow",
      # Le calculateur du modèle de coûts a son écran v2 (comme sur la fiche).
      cost_model: "/app/academy/types/#{t.id}/costs",
      organize: "/app/academy/sessions/new?type=#{t.id}"
    }
  end

  attribute(:upcoming) { |p| p.accueil.upcoming.map { |s| AcademyActivitiesResource.session(p.accueil, s) } }
  attribute(:past) { |p| p.accueil.past.map { |s| AcademyActivitiesResource.session(p.accueil, s) } }

  attribute :next_class_sessions do |p|
    p.accueil.next_class_sessions.map do |rec|
      entry = rec.recordable
      {
        id: rec.id,
        title: rec.title,
        session: rec.bucket.name,
        url: AcademyActivitiesResource.session_link(rec.bucket),
        start: entry.starts_at.iso8601,
        all_day: entry.all_day ? true : false
      }
    end
  end

  # Les notes rendues comme en v1 (ActionText), leurs titres ramenés sous ceux
  # de la page.
  def self.notes(text)
    return nil if text.blank? || text.body.blank?

    fragment = Nokogiri::HTML5.fragment(text.to_s)
    fragment.css("h1, h2").each { _1.name = "h3" }
    fragment.to_html
  end
end
