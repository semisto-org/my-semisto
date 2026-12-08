require "test_helper"

# SUPPRIMER UN CANAL (Michael, 2026-11-02).
#
# Chris avait créé un canal et ne trouvait pas comment le supprimer : le seul
# chemin passait par les réglages des onglets du projet, et seulement pour un
# canal vide. Le geste vit maintenant dans l'en-tête du canal (Messagerie) et
# dans le ··· du salon. Il est réservé à la personne qui a créé le canal et aux
# admins du hub, et il met le canal à la corbeille du projet (restaurable).
class MessagingDeleteChannelTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub).update_column(:role, "member")
    end
    sign_in_as @moi
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Chantier Erpent", kind: "circle", creator: @autre)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @mien = @projet.install_tool!(kind: "campfire", name: "logistique", creator: @moi).root_recording
    @sien = @projet.install_tool!(kind: "campfire", name: "idées", creator: @autre).root_recording
  end

  test "le créateur voit « Supprimer le canal » dans l'en-tête, avec une confirmation" do
    get messagerie_salon_path(@mien)

    assert_select "form[action='#{campfire_path(@mien)}'][data-turbo-confirm*='logistique'] button[data-testid='messagerie-supprimer-canal']"
  end

  test "un membre qui n'a pas créé le canal ne voit pas le geste et prend un 403" do
    get messagerie_salon_path(@sien)
    assert_select "[data-testid='messagerie-supprimer-canal']", count: 0

    delete campfire_path(@sien)
    assert_response :forbidden
    assert_equal "active", @sien.reload.status
  end

  test "un admin du hub peut supprimer le canal d'un autre" do
    Membership.find_by(user: @moi, hub: @hub).update!(role: "admin")

    get messagerie_salon_path(@sien)
    assert_select "[data-testid='messagerie-supprimer-canal']"

    delete campfire_path(@sien)
    assert_equal "trashed", @sien.reload.status
  end

  test "supprimer met le canal à la corbeille du projet et le retire de la Messagerie" do
    @mien.recordable.lines.create!(creator: @moi, body: "Bonjour")

    delete campfire_path(@mien)

    assert_redirected_to messagerie_path
    assert_equal "trashed", @mien.reload.status
    assert_equal [ "idées" ], @projet.salons.map { |t| t.root_recording.title }

    # Le projet n'a plus qu'un canal : la colonne le nomme d'après le projet.
    follow_redirect!
    assert_select "a[data-testid='messagerie-canal'][href='#{messagerie_salon_path(@mien)}']", count: 0
    assert_select "a[data-testid='messagerie-canal'][href='#{messagerie_salon_path(@sien)}']"

    # Le canal ne s'ouvre plus, et on n'y écrit plus.
    get messagerie_salon_path(@mien)
    assert_response :not_found
    get messagerie_salon_path(@mien)
    assert_response :not_found

    # Il attend dans la corbeille du projet, d'où il se restaure.
    get trash_project_path(@projet)
    assert_match "logistique", response.body
  end

  test "le ··· du salon propose aussi le geste à son créateur" do
    get messagerie_salon_path(@mien)
    assert_select "form[action='#{campfire_path(@mien)}'] button[data-testid='chat-delete']", text: "Supprimer le canal"

    get messagerie_salon_path(@sien)
    assert_select "[data-testid='chat-delete']", count: 0
  end
end
