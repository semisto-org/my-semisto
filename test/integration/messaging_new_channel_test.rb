require "test_helper"

# CRÉER UN CANAL DEPUIS LA MESSAGERIE (Michael, 2026-10-28).
#
# « Un utilisateur doit pouvoir créer un canal. Ça ouvre une modale qui demande
# de sélectionner le projet concerné (dont il faut faire partie explicitement,
# pas juste parce qu'on y aurait un accès ouvert), puis le nom du canal, puis ça
# affiche le nouveau canal une fois créé. »
class MessagingNewChannelTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi
    post switch_hub_path(@hub)

    @membre = Project.create!(hub: @hub, name: "Chantier Erpent", kind: "circle", creator: @autre)
    @membre.project_memberships.create!(user: @moi)
    @ouvert = Project.create!(hub: @hub, name: "Projet ouvert", kind: "circle", access: "all_access", creator: @autre)
    @ouvert.project_memberships.create!(user: @autre)
  end

  test "la colonne porte le bouton « Nouveau canal », qui charge la modale dans sa frame" do
    get messagerie_path(liste: 1)

    assert_select "a[data-testid='messagerie-nouveau-canal'][data-turbo-frame='new_channel_modal']"
    assert_select "turbo-frame#new_channel_modal"
  end

  test "la modale ne propose que les projets dont on est membre, pas ceux simplement ouverts" do
    get new_messaging_channel_path, headers: { "Turbo-Frame" => "new_channel_modal" }

    assert_response :success
    assert_select "turbo-frame#new_channel_modal dialog[data-testid='new-channel-modal']"
    assert_select "select[name='project_id'] option", text: "Chantier Erpent"
    assert_select "select[name='project_id'] option", text: "Projet ouvert", count: 0
  end

  test "un admin du hub ne voit pas non plus les projets dont il n'est pas membre" do
    Membership.find_by(user: @moi, hub: @hub).update!(role: "admin")

    get new_messaging_channel_path, headers: { "Turbo-Frame" => "new_channel_modal" }

    assert_select "select[name='project_id'] option", text: "Projet ouvert", count: 0
  end

  test "créer le canal l'installe dans le projet et ouvre le canal" do
    assert_difference -> { @membre.tools.where(kind: "campfire").count }, 1 do
      post messaging_channels_path, params: { project_id: @membre.id, name: "  logistique  " }
    end

    salon = @membre.tools.find_by(kind: "campfire")
    assert_equal "logistique", salon.root_recording.title
    assert salon.enabled
    assert_redirected_to messagerie_salon_path(salon.root_recording)

    follow_redirect!
    assert_select "a[data-testid='messagerie-canal'][aria-current='page']"
  end

  test "un projet dont le chat est éteint le rallume, sans ajouter « Général »" do
    existant = @membre.install_tool!(kind: "campfire", name: "Général", creator: @autre)
    @membre.disable_chat!

    post messaging_channels_path, params: { project_id: @membre.id, name: "idées" }

    assert_equal [ "Général", "idées" ], @membre.salons.map { |t| t.root_recording.title }.sort
    assert existant.reload.enabled
  end

  test "un projet où l'on n'est pas membre est refusé, sans rien créer" do
    assert_no_difference -> { Tool.where(kind: "campfire").count } do
      post messaging_channels_path, params: { project_id: @ouvert.id, name: "intrus" }
    end

    assert_response :unprocessable_entity
    assert_select "[data-testid='new-channel-error']", text: "Choisis le projet du canal."
    # La page entière garde la colonne de la Messagerie, modale ouverte.
    assert_select "[data-testid='messagerie-sommaire'] dialog[data-testid='new-channel-modal']"
  end

  test "un nom vide est refusé" do
    assert_no_difference -> { Tool.where(kind: "campfire").count } do
      post messaging_channels_path, params: { project_id: @membre.id, name: "   " }
    end

    assert_select "[data-testid='new-channel-error']", text: "Donne un nom au canal."
  end

  test "depuis un canal ouvert, son projet est présélectionné" do
    salon = @membre.install_tool!(kind: "campfire", creator: @autre)

    get messagerie_salon_path(salon.root_recording)

    assert_select "a[data-testid='messagerie-nouveau-canal'][href='#{new_messaging_channel_path(project_id: @membre.id)}']"
  end
end
