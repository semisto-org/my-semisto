require "test_helper"

# Refonte, étape 4 (Michael, 2026-10-16) — l'accueil. Depuis le 2026-10-27,
# l'accueil travail est supprimé : un membre actif arrive sur Projets, un membre
# sans rôle d'équipe sur l'accueil de My Semisto.
class AccueilsTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @moi.update!(superadmin: false)
    @moi.interface_grants.destroy_all
    Membership.find_or_create_by!(user: @moi, hub: @hub) { |m| m.role = "member" }
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
  end

  def entrer
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  # ── Le choix de l'accueil ────────────────────────────────────────────────

  test "qui travaille dans un hub arrive sur Projets ; un membre seul sur My Semisto" do
    assert_equal "travail", Accueil.par_defaut(@moi)
    Membership.where(user: @moi).delete_all # sa garde « dernier admin » ne concerne pas ce cas
    assert_equal "membre", Accueil.par_defaut(@moi.reload), "sans hub, l'accueil de My Semisto"
  end

  test "une préférence inconnue est refusée, par le modèle et par la base" do
    assert_not @moi.member.update(accueil: "ailleurs")
    assert_raises(ActiveRecord::StatementInvalid) do
      @moi.member.update_column(:accueil, "ailleurs")
    end
  end

  # 2026-10-27 (Michael) — « On supprime /home/work, la page d'accueil attendue
  # pour un utilisateur actif est Projets ».
  test "/home mène à Projets pour un membre actif, et /home/work aussi" do
    entrer
    get accueil_path
    assert_redirected_to root_path

    get "/home/work"
    assert_redirected_to "/"
    assert_not Rails.application.routes.url_helpers.respond_to?(:accueil_travail_path)
  end

  test "/home mène à My Semisto pour un membre sans rôle d'équipe" do
    sign_in_as @moi
    Membership.where(user: @moi).delete_all
    get accueil_path
    assert_redirected_to my_semisto_dashboard_path
  end

  test "à la connexion, on arrive sur l'accueil" do
    post session_path, params: { email_address: @moi.email_address, password: "password" }
    assert_redirected_to accueil_url
  end

  # ── L'entrée « Accueil » du cadre ────────────────────────────────────

  # 2026-10-28 (Michael) — plus d'entrée « Accueil » : le logo et le titre
  # « My Semisto » y mènent.
  test "le logo de la barre mène à l'accueil de My Semisto et s'y allume" do
    entrer
    # L'accueil renvoie vers l'app React, même en prise d'identité : la page v1 du
    # membre, avec son cadre (que l'adresse dédiée ne porte pas), se lit encore à
    # « /my » avec `?ancienne=1`.
    sur_l_adresse_de_l_app do
      get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@moi.member) }
      get "/my", params: { ancienne: 1 }
      assert_response :success
      assert_select "[data-testid=cadre] [data-testid=cadre-accueil][href=?][aria-current=page]", "/my"
      assert_select "[data-testid=cadre] .my-nav-item[data-testid=cadre-accueil]", 0
      assert_select "[data-testid=accueil-bascule]", 0
      # Une racine ne s'allume qu'à son adresse exacte : sur une sous-page, elle s'éteint.
      get "/my/profile"
      assert_select "[data-testid=cadre] [data-testid=cadre-accueil][aria-current]", 0
    end
    assert_select "[data-testid=accueil-defaut]", 0
  end

  # ── L'accueil membre ─────────────────────────────────────────────────────

  test "l'accueil membre nomme les prochaines formations dans la nouvelle interface" do
    activity = Project.create!(hub: @hub, name: "Taille des fruitiers", kind: "academy", creator: @moi,
                               academy_status: "confirmed", starts_on: Date.current + 10, ends_on: Date.current + 10)
    member = @moi.member
    contact = Contact.find_or_create_by!(hub: @hub, member: member) do |c|
      c.kind = "person"
      c.first_name = "One"
      c.last_name = "Membre"
      c.email = member.email
    end
    activity.update!(access_contact_ids: [ contact.id ])
    accueil_membre
    assert_select "[data-testid=accueil-billet]", text: /Taille des fruitiers/ do
      assert_select ".mh-countdown", I18n.t("my_semisto.home.tickets.in_days", count: 10)
    end
  end

  # 2026-10-28 (Michael) — les dates d'une activité vivent sur ses séances : une
  # activité sans `starts_on` mais avec des séances n'est pas « non définie ».
  test "l'accueil membre date les prochaines activités par leurs séances" do
    activity = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt", kind: "academy", creator: @moi,
                               academy_status: "confirmed")
    contact = Contact.find_or_create_by!(hub: @hub, member: @moi.member) do |c|
      c.kind = "person"
      c.first_name = "One"
      c.last_name = "Membre"
      c.email = @moi.member.email
    end
    activity.update!(access_contact_ids: [ contact.id ])
    schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    premier = Date.new(Date.current.year + 1, 3, 8)
    [ premier, premier + 4 ].each do |jour|
      Recording.compose!(bucket: activity, creator: @moi, parent: schedule, title: "Séance",
                         recordable: ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 9),
                                                       ends_at: jour.in_time_zone.change(hour: 17)))
    end
    annulee = Recording.compose!(bucket: activity, creator: @moi, parent: schedule, title: "Annulée",
                                 recordable: ScheduleEntry.new(starts_at: (premier + 30).in_time_zone))
    annulee.recordable.update_columns(cancelled_at: Time.current)
    accueil_membre
    assert_select "[data-testid=accueil-attend] h2", text: I18n.t("my_semisto.home.waiting.title")
    assert_select "[data-testid=accueil-billet]", text: /Focus sur mon jardin-forêt/ do
      assert_select ".mh-ticket__day", "8"
      assert_select ".mh-ticket__meta", text: /9h à 17h/
    end
    assert_no_match "Dates non définies", response.body
  end

  # ── Les nouvelles du mois (étape 4b) ─────────────────────────────────────

  def nouvelle(titre, corps, categorie: "Nouvelles du mois", hub: @hub, il_y_a: 0)
    qg = hub.ensure_hq!(@moi)
    board = (qg.tools.find_by(kind: "message_board") || qg.install_tool!(kind: "message_board", name: "Fil", creator: @moi)).root_recording
    cat = MessageCategory.find_by(bucket: qg, name: categorie) || MessageCategory.append(qg, { name: categorie }, by: MessageCategory::SYSTEME)
    rec = Recording.compose!(bucket: qg, creator: @moi, parent: board, recordable: Message.new(body: corps), title: titre)
    rec.recordable.categorize!(cat)
    rec.update_columns(created_at: il_y_a.days.ago)
    rec
  end

  # L'accueil v1 reste servi sur l'adresse dédiée du portail : la session du portail
  # de la personne l'y lit (sur /my, il renvoie vers l'app React).
  def accueil_membre
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@moi.member) }
    get "/my"
    assert_response :success
  end

  # Le bloc « nouvelles » de l'accueil n'est dessiné que dans le cadre de l'app, que
  # l'adresse dédiée ne porte pas : la règle (laquelle, tronquée ou non) se mesure sur
  # l'accueil que lit l'écran React (`AccueilMembre#news`, GET /api/v1/my/member_home).
  def nouvelles_de_l_accueil
    entrer
    get "/api/v1/my/member_home"
    assert_response :success
    JSON.parse(response.body).dig("member_home", "news")
  end

  test "l'accueil membre montre la dernière nouvelle du mois du fil du QG" do
    nouvelle("Septembre au verger", "<p>La récolte des noix.</p>", il_y_a: 30)
    nouvelle("Octobre en forêt", "<p>Les plantations commencent.</p>", il_y_a: 1)
    nouvelle("Ordre du jour du CA", "<p>Interne.</p>", categorie: "Annonce")
    derniere = nouvelles_de_l_accueil
    assert_equal "Octobre en forêt", derniere["title"]
    assert_match(/Les plantations commencent/, derniere["lead"])
  end

  test "une nouvelle mise à la corbeille quitte l'accueil, la précédente revient" do
    nouvelle("Septembre au verger", "<p>La récolte des noix.</p>", il_y_a: 30)
    octobre = nouvelle("Octobre en forêt", "<p>Les plantations commencent.</p>", il_y_a: 1)
    octobre.update!(status: "trashed")
    assert_equal "Septembre au verger", nouvelles_de_l_accueil["title"]
  end

  test "pas de nouvelle sans la catégorie" do
    nouvelle("Ordre du jour du CA", "<p>Interne.</p>", categorie: "Annonce")
    assert_nil nouvelles_de_l_accueil
  end

  test "seuls les QG des hubs où l'on est membre comptent" do
    ailleurs = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-4b", currency: "EUR")
    nouvelle("Nouvelles d'un autre hub", "<p>Ailleurs.</p>", hub: ailleurs)
    assert_nil MySemisto::NouvellesDuMois.pour(@moi.member)
  end

  test "une nouvelle longue est coupée sur l'accueil, avec « Lire la suite » vers la page entière" do
    longue = nouvelle("Octobre en forêt", "<p>#{"Les plantations commencent au verger. " * 40}</p><p>Fin du message.</p>")
    derniere = nouvelles_de_l_accueil
    assert derniere["lead"].end_with?("…"), "une nouvelle longue est coupée sur l'accueil"
    assert_no_match(/Fin du message/, derniere["lead"])
    assert_equal "/app/news/#{longue.id}", derniere["url"], "« Lire la suite » mène à la page entière"

    accueil_membre
    get "/my/news/#{longue.id}"
    assert_response :success
    assert_select "[data-testid=nouvelle] h1", "Octobre en forêt"
    assert_select "[data-testid=nouvelle]", text: /Fin du message/
    assert_select "[data-testid=nouvelle-retour][href=?]", "/"
  end

  test "une nouvelle courte se lit entière dans le chapeau" do
    nouvelle("Octobre en forêt", "<p>Les plantations commencent.</p>")
    assert_equal "Les plantations commencent.", nouvelles_de_l_accueil["lead"], "une nouvelle courte se lit entière"
  end

  test "la page d'une nouvelle est fermée à qui n'est pas membre de son hub" do
    ailleurs = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-4b-page", currency: "EUR")
    hors = nouvelle("Nouvelles d'un autre hub", "<p>Ailleurs.</p>", hub: ailleurs)
    autre_cat = nouvelle("Ordre du jour du CA", "<p>Interne.</p>", categorie: "Annonce")
    accueil_membre
    get "/my/news/#{hors.id}"
    assert_response :not_found
    get "/my/news/#{autre_cat.id}"
    assert_response :not_found
  end
end
