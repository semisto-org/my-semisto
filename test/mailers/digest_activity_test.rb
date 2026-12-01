require "test_helper"

# Boucle « emails utiles », tour 2 (2026-09-27) — L'ACTIVITÉ QUI COMPTE POUR MOI.
#
# Le corpus de prod disait : 88 % des lignes de Michael étaient ses propres
# gestes ; 24 % seulement de celles de François venaient de ses projets ; 57 %
# étaient des espèces de palette ; aucune ligne ne disait qui avait fait quoi.
# Ce banc tient la réponse, règle par règle (ISC-6, 7, 9, 10, 11, 13, 14).
class DigestActivityTest < ActionMailer::TestCase
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @julie = users(:two)
    [ @moi, @julie ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = projet("Jardins d'ici", membre: true)
    @board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @julie).root_recording
  end

  test "mes propres gestes ne sont pas lus : un objet que j'ai été seul à toucher disparaît" do
    publier("Mon brouillon", auteur: @moi)
    hier!

    assert DailyDigest.new(user: @moi).empty?, "rien que mes gestes : pas de mail"
  end

  test "chaque ligne dit qui a fait quoi, le geste le plus parlant nomme la ligne" do
    haie = publier("Planter la haie", auteur: @julie)
    haie.record_event!(actor: @julie, action: "completed")
    hier!

    corps = DigestMailer.daily(@moi).html_part.body.to_s
    assert_match(%r{<strong>#{Regexp.escape(@julie.display_name)}</strong>\s+a terminé\s+<a [^>]+>Planter la haie</a>}, corps)
  end

  test "une fournée d'espèces de palette tient en UNE ligne" do
    racine = @projet.install_tool!(kind: "palette", name: "Palette végétale", creator: @julie).root_recording
    %w[Castanea\ sativa Ribes\ nigrum Corylus\ avellana].each do |nom|
      Recording.compose!(bucket: @projet, creator: @julie, parent: racine,
                         recordable: PaletteItem.new(strata: "shrub", name: nom), title: nom)
               .record_event!(actor: @julie, action: "created")
    end
    hier!

    digest = DailyDigest.new(user: @moi)
    assert_equal 1, digest.touched_count, "trois espèces = une nouveauté"
    corps = DigestMailer.daily(@moi).html_part.body.to_s
    assert_includes corps, "a ajouté 3 espèces à"
    refute_includes corps, "Ribes nigrum"
  end

  test "un projet où je ne suis pas n'est qu'une mention, et seul il ne fait pas de mail" do
    ailleurs = projet("Beauvechain", membre: false) # ouvert à tout le hub
    tableau = ailleurs.install_tool!(kind: "message_board", name: "Annonces", creator: @julie).root_recording
    Recording.compose!(bucket: ailleurs, creator: @julie, parent: tableau, recordable: Message.new, title: "Relevé du terrain")
             .record_event!(actor: @julie, action: "created")
    hier!

    assert DailyDigest.new(user: @moi).empty?, "rien dans MES projets : pas de mail"

    publier("Programme d'automne", auteur: @julie)
    hier!
    corps = DigestMailer.daily(@moi).html_part.body.to_s
    assert_includes corps, "Ailleurs dans le hub"
    assert_includes corps, "Beauvechain</a> (1)"
    refute_includes corps, "Relevé du terrain", "l'objet d'un autre projet n'est pas listé"
    assert_equal "My Semisto — 1 nouveauté dans tes projets", DigestMailer.daily(@moi).subject
  end

  test "cinq lignes par projet, puis un lien vers son activité" do
    7.times { |i| publier("Sujet #{i}", auteur: @julie) }
    hier!

    entree = DailyDigest.new(user: @moi).blocks.first[:projects].first
    assert_equal 5, entree[:lines].size
    assert_equal 2, entree[:extra]
    corps = DigestMailer.daily(@moi).html_part.body.to_s
    assert_includes corps, "et 2 autres nouveautés"
    assert_includes corps, Rails.application.routes.url_helpers.project_activity_url(@projet, **ActionMailer::Base.default_url_options)
  end

  test "la version texte suit le même ordre et la même grammaire" do
    publier("Planter la haie", auteur: @julie)
    hier!

    texte = DigestMailer.daily(@moi).text_part.body.to_s
    assert_includes texte, "DANS TES PROJETS"
    assert_includes texte, "#{@julie.display_name} a créé Planter la haie"
  end

  private

  def projet(nom, membre:)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @julie, access: "all_access")
    p.project_memberships.create!(user: @julie)
    p.project_memberships.create!(user: @moi) if membre
    p
  end

  def publier(titre, auteur:)
    Recording.compose!(bucket: @projet, creator: auteur, parent: @board, recordable: Message.new, title: titre)
             .tap { |r| r.record_event!(actor: auteur, action: "created") }
  end

  def hier!
    veille = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(veille.year, veille.month, veille.day, 12, 0))
  end
end
