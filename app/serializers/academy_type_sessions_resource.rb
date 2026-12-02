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

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_type_sessions

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets }

  attribute :type do |p|
    t = p.type
    {
      id: t.id,
      nom: t.name,
      couleur: t.color,
      # Des descriptions importées de l'ancienne app contiennent du HTML (v1 : strip_tags).
      description: ActionController::Base.helpers.strip_tags(t.description.to_s).squish,
      site_web: UrlWeb.sure(t.website_url), # un lien seulement vers une adresse http(s)
      notes_html: self.class.notes(t.notes),
      etapes: p.etapes
    }
  end

  # Le prix TVAC du modèle de coûts, quand le type en a un (v1 : `cost_model.present?`).
  attribute :modele_couts do |p|
    { prix_cents: (PriceEstimate.for_type(p.type).price_incl_vat_cents if p.type.cost_model.present?) }
  end

  attribute :liens do |p|
    t = p.type
    {
      catalogue: "/app/academy/types",
      fiche: "/app/academy/types/#{t.id}",
      workflow: "/app/academy/types/#{t.id}/workflow",
      # Le calculateur du modèle de coûts reste un écran v1 (comme sur la fiche).
      modele_couts: CHEMINS.edit_academio_type_path(t, retour: "activite", anchor: "price-calculator"),
      organiser: "/app/academy/nouvelle?type=#{t.id}"
    }
  end

  attribute(:a_venir) { |p| p.accueil.a_venir.map { |s| AcademyActivitiesResource.session(p.accueil, s) } }
  attribute(:passees) { |p| p.accueil.passees.map { |s| AcademyActivitiesResource.session(p.accueil, s) } }

  attribute :prochaines_seances do |p|
    p.accueil.prochaines_seances.map do |rec|
      entree = rec.recordable
      {
        id: rec.id,
        titre: rec.title,
        session: rec.bucket.name,
        url: AcademyActivitiesResource.lien_session(rec.bucket),
        debut: entree.starts_at.iso8601,
        journee: entree.all_day ? true : false
      }
    end
  end

  # Les notes rendues comme en v1 (ActionText), leurs titres ramenés sous ceux
  # de la page.
  def self.notes(texte)
    return nil if texte.blank? || texte.body.blank?

    fragment = Nokogiri::HTML5.fragment(texte.to_s)
    fragment.css("h1, h2").each { _1.name = "h3" }
    fragment.to_html
  end
end
