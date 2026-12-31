require "test_helper"

# ISC-148 — le bloc « En publiant, prévenir… » doit dire QUI on dérange : le
# nombre réel d'abonnés du projet, et leurs visages. Le premier mode était une
# étiquette muette, et — défaut caché derrière elle — il ne prévenait en fait
# personne, puisqu'il lisait les abonnés du recording tout juste composé.
#
# Le composeur d'un projet ordinaire est celui de l'app React (#294) : ses phrases (0, 1 ou N personnes
# abonnées) sont prouvées par `Document.test.tsx` et la liste des abonnés (sans moi, sans qui a coupé ses
# notifications, sans Nova) par `api_my_project_documents_test`. Le bloc v1 reste servi pour une session
# Academy : ses sondes de structure tiennent donc sur une session, et la publication sur un projet ordinaire.
class NotifyChooserWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @session = session_academy!(hub: @hub, user: @user)
    @vault_session = @session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  test "le bloc annonce le nombre d'abonnés et rend leurs avatars" do
    others = 3.times.map { |i| join!(member!("abonne#{i}@example.com"), @session) }

    get new_vault_document_path(@vault_session)
    assert_response :success

    assert_select "[data-testid='notify-subscribers-label']", text: /3 personnes abonnées/
    assert_select "[data-testid='notify-subscriber']", others.size
    assert_select "[data-testid='notify-subscriber-avatars']", 1
  end

  # Le piège français : `count: 0` prend la forme singulière. Sans clé `zero`,
  # un projet sans autre abonné annoncerait « la seule autre personne abonnée ».
  test "zéro abonné donne une phrase honnête, jamais « 0 personne »" do
    get new_vault_document_path(@vault_session)
    assert_response :success

    label = css_select("[data-testid='notify-subscribers-label']").first.text.strip
    assert_equal "Personne d'autre ne suit ce projet", label
    assert_no_match(/\b0\b/, label)
    assert_no_match(/seule/, label)
    assert_select "[data-testid='notify-subscriber']", 0
  end

  test "un seul abonné n'est pas annoncé au pluriel" do
    join!(member!("unique@example.com"), @session)

    get new_vault_document_path(@vault_session)
    assert_select "[data-testid='notify-subscribers-label']", text: /La seule autre personne abonnée/
    assert_select "[data-testid='notify-subscriber']", 1
  end

  # Le compte suit les ABONNÉS, pas les membres : un membre qui a coupé ses
  # notifications sur ce projet n'est ni compté ni montré. Nova non plus — elle
  # est membre de chaque projet, et l'annoncer ferait mentir le bloc.
  test "un membre qui a coupé ses notifications n'est ni compté ni montré" do
    subscribed = join!(member!("suit@example.com"), @session)
    muted = member!("silence@example.com")
    @session.project_memberships.create!(user: muted, notify: false)

    get new_vault_document_path(@vault_session)
    assert_select "[data-testid='notify-subscribers-label']", text: /La seule autre personne abonnée/
    assert_select "[data-testid='notify-subscriber']", 1

    assert_equal [ subscribed ], @session.notified_members.to_a - [ @user ]
    assert_includes @session.members, User.nova, "Nova est bien membre du projet…"
    assert_not_includes @session.notified_members, User.nova, "…mais ne compte pas comme abonnée"
  end

  # Le bloc annoncerait n'importe quoi s'il ne décrivait pas ce qui se passe
  # vraiment à la publication : le mode par défaut ne prévenait personne.
  test "publier en mode abonnés prévient exactement les personnes annoncées" do
    subscribed = join!(member!("prevenu@example.com"))
    muted = member!("pas-prevenu@example.com")
    @project.project_memberships.create!(user: muted, notify: false)

    assert_difference -> { Notification.count }, 1 do
      post vault_documents_path(@vault),
           params: { document: { title: "Charte", body: "<div>Les règles</div>" }, notify: "subscribers" }
    end

    notification = Notification.order(:id).last
    assert_equal subscribed, notification.recipient
    assert_equal "document", notification.kind
  end

  private
    def member!(email)
      user = User.create!(email_address: email, password: "password", full_name: email.split("@").first)
      Membership.find_or_create_by!(user: user, hub: @hub) { |m| m.role = "member" }
      user
    end

    def join!(user, project = @project)
      project.project_memberships.find_or_create_by!(user: user)
      user
    end
end
