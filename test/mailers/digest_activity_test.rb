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
    @me = users(:one)
    @julie = users(:two)
    [ @me, @julie ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = project("Jardins d'ici", member: true)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @julie).root_recording
  end

  test "mes propres gestes ne sont pas lus : un objet que j'ai été seul à toucher disparaît" do
    publish("Mon brouillon", author: @me)
    yesterday_activity!

    assert DailyDigest.new(user: @me).empty?, "rien que mes gestes : pas de mail"
  end

  test "chaque ligne dit qui a fait quoi, le geste le plus parlant nomme la ligne" do
    hedge = publish("Planter la haie", author: @julie)
    hedge.record_event!(actor: @julie, action: "completed")
    yesterday_activity!

    body = DigestMailer.daily(@me).html_part.body.to_s
    assert_match(%r{<strong>#{Regexp.escape(@julie.display_name)}</strong>\s+a terminé\s+<a [^>]+>Planter la haie</a>}, body)
  end

  test "une fournée d'espèces de palette tient en UNE ligne" do
    root = @project.install_tool!(kind: "palette", name: "Palette végétale", creator: @julie).root_recording
    %w[Castanea\ sativa Ribes\ nigrum Corylus\ avellana].each do |name|
      Recording.compose!(bucket: @project, creator: @julie, parent: root,
                         recordable: PaletteItem.new(strata: "shrub", name: name), title: name)
               .record_event!(actor: @julie, action: "created")
    end
    yesterday_activity!

    digest = DailyDigest.new(user: @me)
    assert_equal 1, digest.touched_count, "trois espèces = une nouveauté"
    body = DigestMailer.daily(@me).html_part.body.to_s
    assert_includes body, "a ajouté 3 espèces à"
    refute_includes body, "Ribes nigrum"
  end

  test "un projet où je ne suis pas n'est qu'une mention, et seul il ne fait pas de mail" do
    elsewhere = project("Beauvechain", member: false) # ouvert à tout le hub
    table = elsewhere.install_tool!(kind: "message_board", name: "Annonces", creator: @julie).root_recording
    Recording.compose!(bucket: elsewhere, creator: @julie, parent: table, recordable: Message.new, title: "Relevé du terrain")
             .record_event!(actor: @julie, action: "created")
    yesterday_activity!

    assert DailyDigest.new(user: @me).empty?, "rien dans MES projets : pas de mail"

    publish("Programme d'automne", author: @julie)
    yesterday_activity!
    body = DigestMailer.daily(@me).html_part.body.to_s
    assert_includes body, "Ailleurs dans le hub"
    assert_includes body, "Beauvechain</a> (1)"
    refute_includes body, "Relevé du terrain", "l'objet d'un autre projet n'est pas listé"
    assert_equal "My Semisto : 1 nouveauté dans tes projets", DigestMailer.daily(@me).subject
  end

  test "cinq lignes par projet, puis un lien vers son activité" do
    7.times { |i| publish("Sujet #{i}", author: @julie) }
    yesterday_activity!

    entry = DailyDigest.new(user: @me).blocks.first[:projects].first
    assert_equal 5, entry[:lines].size
    assert_equal 2, entry[:extra]
    body = DigestMailer.daily(@me).html_part.body.to_s
    assert_includes body, "et 2 autres nouveautés"
    assert_includes body, Rails.application.routes.url_helpers.project_activity_url(@project, **ActionMailer::Base.default_url_options)
  end

  test "la version texte suit le même ordre et la même grammaire" do
    publish("Planter la haie", author: @julie)
    yesterday_activity!

    text = DigestMailer.daily(@me).text_part.body.to_s
    assert_includes text, "DANS TES PROJETS"
    assert_includes text, "#{@julie.display_name} a créé Planter la haie"
  end

  private

  def project(name, member:)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @julie, access: "all_access")
    p.project_memberships.create!(user: @julie)
    p.project_memberships.create!(user: @me) if member
    p
  end

  def publish(title, author:)
    Recording.compose!(bucket: @project, creator: author, parent: @board, recordable: Message.new, title: title)
             .tap { |r| r.record_event!(actor: author, action: "created") }
  end

  def yesterday_activity!
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))
  end
end
