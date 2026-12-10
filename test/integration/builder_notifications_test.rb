require "test_helper"

# ISC-1138 (#1181) — LES NOTIFICATIONS DU BUILDER SE VOIENT DEPUIS TOUS LES HUBS.
#
# Sans ça, le Builder serait une promesse creuse : l'auteure wallonne d'une
# demande commentée par un catalan recevrait bien sa notification — dans un hub
# dont elle n'est pas membre, donc nulle part. Le hub du bucket (le hub produit)
# est exactement le mauvais hub.
#
# Et le filet inverse, qui compte autant : l'isolation ordinaire (ISC-195) ne
# bouge pas — une notification de Catalunya reste invisible depuis la Wallonie.
class BuilderNotificationsTest < ActionDispatch::IntegrationTest
  setup do
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @auteur = users(:two)          # membre de la Wallonie seulement
    @commentateur = users(:one)
    @catalan = User.create!(email_address: "cat-notif@example.com", password: "password", first_name: "Nuria")
    Membership.create!(user: @catalan, hub: @catalunya, role: "member")

    @demande = Recording.compose!(bucket: Project.builder, creator: @auteur,
                                  recordable: BuilderRequest.new(kind: "idea"),
                                  title: "Un filtre par pôle")
    @demande.subscribe!(@auteur)
  end

  test "une notification née dans le Builder porte un hub NUL" do
    @demande.comment!(creator: @commentateur, body: "<div>Bonne idée</div>")

    notification = Notification.where(recipient: @auteur, recording: @demande).last
    assert_not_nil notification
    assert_nil notification.hub_id,
      "le hub du bucket est le hub produit : le poser rendrait la notification invisible partout"
  end

  test "l'auteure la voit dans « Hey ! » et dans le compteur, depuis SON hub" do
    @demande.comment!(creator: @commentateur, body: "<div>Bonne idée</div>")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get panneau_notifications_path
    assert_response :success
    assert_includes response.body, "Un filtre par pôle"
    assert_select "[data-testid=notif-item]", minimum: 1

    assert_equal 1, Notification.where(recipient: @auteur).in_hub(@wallonie).unread.count
  end

  test "un abonné qui n'est membre QUE de Catalunya la voit depuis Catalunya" do
    @demande.subscribe!(@catalan)
    @demande.comment!(creator: @commentateur, body: "<div>Bonne idée</div>")

    assert_equal 1, Notification.where(recipient: @catalan).in_hub(@catalunya).count

    sign_in_as @catalan
    post switch_hub_path(@catalunya)
    get panneau_notifications_path
    assert_response :success
    assert_includes response.body, "Un filtre par pôle"
  end

  # ANTI-RÉGRESSION ISC-195 — le filet inverse.
  test "une notification ordinaire de Catalunya reste invisible depuis la Wallonie" do
    projet = Project.create!(hub: @catalunya, name: "Hort", kind: "circle", creator: @catalan)
    projet.project_memberships.create!(user: @commentateur)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @catalan).root_recording
    message = Recording.compose!(bucket: projet, creator: @catalan, parent: board,
                                 recordable: Message.new, title: "Secret catalan")
    message.subscribe!(@commentateur)
    message.comment!(creator: @catalan, body: "<div>Hola</div>")

    notification = Notification.where(recipient: @commentateur, recording: message).last
    assert_equal @catalunya.id, notification.hub_id

    assert_not_includes Notification.where(recipient: @commentateur).in_hub(@wallonie).pluck(:id),
                        notification.id,
                        "ouvrir aux notifications SANS hub ne doit rien ouvrir d'autre"
  end

  test "le compteur global les compte, quel que soit le hub courant" do
    @demande.comment!(creator: @commentateur, body: "<div>Bonne idée</div>")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get root_path(ancienne: 1)
    assert_response :success
    assert_equal 1, Notification.unread_count_for(@auteur)
  end

  test "la ligne de notification NOMME la demande et pointe sa fiche" do
    @demande.comment!(creator: @commentateur, body: "<div>Bonne idée</div>")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get panneau_notifications_path
    assert_select "a[href=?]", open_notification_path(Notification.where(recipient: @auteur).last),
      minimum: 1
    # Et la porte d'ouverture mène bien à la fiche, par le deep link de la spine.
    get open_notification_path(Notification.where(recipient: @auteur).last)
    assert_redirected_to builder_request_path(@demande)
  end

  # ── ISC-1157 (#1184) — « TA DEMANDE AVANCE » ────────────────────────────────
  #
  # Trois cercles apprennent qu'une demande bouge : celui qui a demandé, ceux qui
  # ont dit « moi aussi », ceux qui suivent le fil. Et l'acteur, jamais — on ne
  # se prévient pas d'un geste qu'on vient de faire.

  test "une transition prévient l'auteur, les votants et les abonnés — jamais l'acteur" do
    votant = @commentateur
    @demande.recordable.vote!(votant)
    @demande.subscribe!(@catalan)

    assert_difference -> { Notification.where(kind: "builder_status").count }, 3 do
      @demande.recordable.transition!(to: "planned", by: batisseur,
                                      note: "On s'en occupe dans les prochaines semaines.")
    end

    prevenus = Notification.where(kind: "builder_status").map(&:recipient)
    assert_includes prevenus, @auteur
    assert_includes prevenus, votant
    assert_includes prevenus, @catalan
    assert_not_includes prevenus, batisseur, "l'acteur ne reçoit pas sa propre nouvelle"
  end

  test "le compteur de « Hey ! » de l'auteure monte, depuis SON hub" do
    avant = Notification.where(recipient: @auteur).in_hub(@wallonie).unread.count

    @demande.recordable.transition!(to: "considering", by: batisseur)

    assert_equal avant + 1, Notification.where(recipient: @auteur).in_hub(@wallonie).unread.count,
      "la notification du Builder porte un hub NUL : elle doit se voir depuis celui de l'auteure"
  end

  test "qui a coupé builder_status dans ses préférences n'en reçoit pas" do
    @auteur.update!(muted_notification_kinds: [ "builder_status" ])

    assert_no_difference -> { Notification.where(kind: "builder_status", recipient: @auteur).count } do
      @demande.recordable.transition!(to: "considering", by: batisseur)
    end
    assert_includes User::MUTABLE_NOTIFICATION_KINDS, "builder_status",
      "un canal qu'on reçoit sans l'avoir demandé (la voix abonne) doit pouvoir se couper"
  end

  test "la ligne de « Hey ! » dit le NOUVEAU statut et l'extrait de la note" do
    @demande.recordable.transition!(to: "planned", by: batisseur,
                                    note: "On s'en occupe dans les prochaines semaines, promis.")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-builder-status]", text: /Planifié/
    assert_select "[data-testid=notif-builder-note]", text: /prochaines semaines/
  end

  test "un REFUS porte sa raison à même la ligne" do
    @demande.recordable.transition!(to: "declined", by: batisseur,
                                    reason: "Le calendrier vient d'une source externe qu'on ne maîtrise pas.")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get panneau_notifications_path
    assert_select "[data-testid=notif-builder-status]", text: /Refusé : Le calendrier vient/
  end

  test "la notification de LIVRAISON appelle une réponse" do
    @demande.recordable.update_columns(status: "in_progress")
    @demande.recordable.transition!(to: "delivered", by: batisseur, note: "C'est en ligne.")

    sign_in_as @auteur
    post switch_hub_path(@wallonie)
    get panneau_notifications_path
    assert_select "[data-testid=notif-builder-ask]", minimum: 1
  end

  private

  # Un bâtisseur à part : il porte le grant global, et il n'est PAS l'auteure de
  # la demande — sans quoi la moitié de ces bancs se prouverait toute seule.
  def batisseur
    @batisseur ||= User.create!(email_address: "batisseur-notif@example.com", password: "password",
                                first_name: "Bea").tap do |user|
      Membership.create!(user: user, hub: @wallonie, role: "member")
      InterfaceGrant.create!(user: user, interface: "builder", hub: nil)
    end
  end
end
