# v2 : la fiche d'un type d'activité (`GET /api/v1/my/academy/types/:id`), ce
# que l'écran v1 `/academio/types/:id/edit` pré-remplit : le gabarit complet
# (nom, description, notes, page web, question d'inscription, Experience,
# couleur, prix de base et autres tarifs, packs, formateur·rices par défaut,
# emails automatiques), le modèle de coûts en lecture, et le décompte des
# sessions que la suppression détacherait.
#
# L'écran écrit par `PATCH /api/v1/academio/types/:id` (mêmes champs que le
# formulaire v1, `TrainingType::EDITABLE_ATTRIBUTES`).
class AcademyTypeResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_type

  attribute(:id) { |f| f.type.id }
  attribute(:nom) { |f| f.type.name }
  attribute(:description) { |f| f.type.description.to_s }
  attribute(:notes) { |f| HtmlRiche.assaini(f.type.notes) } # durcissement : HTML passé au crible
  # L'éditeur garde les fichiers joints : le corps avec ses pièces
  # (`<action-text-attachment sgid>`, renvoyé tel quel par PATCH) tant que chacune
  # est un fichier du stockage ; autre chose, et les notes se modifient en v1.
  attribute(:notes_editable) { |f| EditeurRiche.relisible_avec_pieces?(f.type.notes) }
  attribute(:notes_source_html) { |f| FilDuRecording.source_html_avec_pieces(f.type.notes) if EditeurRiche.relisible_avec_pieces?(f.type.notes) }
  attribute(:site_web) { |f| f.type.website_url.to_s }
  attribute(:question) { |f| { texte: f.type.registration_question.to_s, obligatoire: f.type.registration_question_required } }
  attribute(:experience) { |f| f.type.experience }
  attribute(:couleur) { |f| f.type.color }
  attribute(:couleurs) do |_|
    TrainingType::COLORS.map { |hex| { hex: hex, nom: AcademyTypesResource.couleur_nom(hex) } }
  end

  # Le premier tarif est le prix de base (`ParticipantList#base_category`), les
  # suivants les « autres tarifs » (enfant, bourse…).
  attribute(:tarifs) do |f|
    f.type.default_categories.map do |c|
      { libelle: c[:label].to_s, prix_cents: c[:price_cents], acompte_cents: c[:deposit_cents], places: c[:max_spots] }
    end
  end
  attribute(:packs) do |f|
    f.type.default_packs.map { |p| { nom: p[:name].to_s, prix_cents: p[:price_cents], acompte_cents: p[:deposit_cents] } }
  end

  attribute(:formateurs) { |f| f.type.trainer_ids_du_hub } # durcissement : sans les contacts disparus
  attribute(:formateurs_proposables) { |f| f.proposables.map { |c| { id: c.id, nom: c.display_name } } }

  attribute(:emails) do |f|
    TrainingType::EMAIL_KINDS.map do |kind|
      { cle: kind, libelle: I18n.t("academio.types.emails.#{kind}"), actif: f.type.email_enabled?(kind) }
    end
  end

  attribute(:modele_couts) { |f| AcademyTypeResource.modele_couts(PriceEstimate.for_type(f.type)) }

  attribute(:sessions_rattachees) { |f| f.sessions_rattachees }
  attribute(:etapes) { |f| f.etapes }

  attribute(:liens) do |f|
    {
      catalogue: "/app/academy/types",
      workflow: "/app/academy/types/#{f.type.id}/workflow",
      activite: AcademyTypesResource.page(f.type.id),
      # Le calculateur du modèle de coûts a son écran v2.
      modele_couts: "/app/academy/types/#{f.type.id}/couts",
      # Des notes avec un contenu que l'éditeur ne garde pas (tableau, filet…) se modifient encore en v1.
      edition_v1: CHEMINS.edit_academio_type_path(f.type)
    }
  end

  # Le modèle de coûts en lecture : les résultats que l'écran v1 affiche.
  def self.modele_couts(estimation)
    {
      renseigne: estimation.source == "type",
      participants: estimation.participants,
      marge_pourcent: estimation.margin_percent.to_f,
      cout_total_cents: estimation.total_cost_cents,
      cout_par_place_cents: estimation.cost_per_participant_cents,
      prix_conseille_cents: estimation.price_incl_vat_cents,
      prix_pratique_cents: estimation.practiced_price_incl_vat_cents,
      seuil_participants: estimation.break_even_participants
    }
  end
end
