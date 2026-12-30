require "test_helper"

# La porte /ouvrir et `LienV2`, type par type, pour les types ajoutés au balayage « écran React
# quand il existe » : un commentaire (le fil de ce qu'il commente, à son ancre), un groupe de
# tâches (sa liste), un contact (sa fiche, clée par l'id du contact) et les éléments d'une session
# Academy (la page de la session, clée par le recording de sa liste de participants).
# Chaque porte garde son hub : un élément d'un hub dont je ne suis pas membre répond 404 et ne
# pose rien dans la session.
class OuvrirTypesReactTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @moi
  end

  def monter_projet(hub:, createur:)
    Current.set(user: createur, hub: hub) do
      project = Project.create!(hub: hub, name: "Verger des types", kind: "circle", creator: createur, access: "invite_only")
      project.project_memberships.create!(user: createur)
      yield project
    end
  end

  def poser_message(project, creator)
    table = project.install_tool!(kind: "message_board", creator: creator).root_recording
    message = Recording.compose!(bucket: project, creator: creator, parent: table, recordable: Message.new, title: "Annonce")
    [ table, message ]
  end

  test "un commentaire s'ouvre dans le fil de son message, à son ancre" do
    comment = project = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      project = p
      _, message = poser_message(p, @moi)
      comment = Recording.compose!(bucket: p, creator: @moi, parent: message, recordable: Comment.new(body: "Bravo"), title: "Bravo")
    end
    get "/open/recording/#{comment.id}"
    assert_redirected_to "/app/projects/#{project.id}/messages/#{comment.parent_id}#comment-#{comment.id}"
    assert_equal @hub.id, session[:hub_id]
  end

  test "un commentaire d'un élément sans écran React garde sa page v1 : pas d'ancre vers le vide" do
    target = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      palette = p.install_tool!(kind: "palette", creator: @moi).root_recording
      target = Recording.compose!(bucket: p, creator: @moi, parent: palette, recordable: Comment.new(body: "Teinte"), title: "Teinte")
    end
    assert_nil LienV2.app_path(target)
  end

  test "un groupe de tâches s'ouvre sur la page de sa liste" do
    group = list = project = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      project = p
      todoset = p.install_tool!(kind: "todoset", creator: @moi).root_recording
      list = Recording.compose!(bucket: p, creator: @moi, parent: todoset, recordable: Todolist.new, title: "Chantier")
      group = Recording.compose!(bucket: p, creator: @moi, parent: list, recordable: TodoGroup.new, title: "Taille")
    end
    get "/open/recording/#{group.id}"
    assert_redirected_to "/app/projects/#{project.id}/todolists/#{list.id}"
  end

  test "les éléments d'une session Academy s'ouvrent sur la page React de la session" do
    session_a = session_academy!(hub: @hub, user: @moi)
    list = Current.set(user: @moi, hub: @hub) { session_a.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording }
    category = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: session_a, creator: @moi, parent: list, recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 9000), title: "Plein tarif")
    end
    [ list, category ].each do |item|
      get "/open/recording/#{item.id}"
      assert_redirected_to "/app/academy/sessions/#{list.id}", item.recordable_type
    end
  end

  test "un outil Participants d'un projet ordinaire s'ouvre sur son écran React" do
    list = nil
    project = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      project = p
      list = p.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    end
    assert_equal "/projects/#{project.id}/participants/#{list.id}", LienV2.app_path(list)
    get "/open/recording/#{list.id}"
    assert_redirected_to "/app/projects/#{project.id}/participants/#{list.id}"
  end

  test "la fiche d'un contact est clée par l'id du contact, pas par celui du recording" do
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Camille", last_name: "Exemple")
    recording = contact.recording_for_spine
    assert_equal "/contacts/#{contact.id}", LienV2.app_path(recording)
    assert_equal "/app/contacts/#{contact.id}", LienV2.app_url_path(recording)
  end

  test "un commentaire, un groupe ou une session d'un hub dont je ne suis pas membre : 404, sans fuite" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @autre, role: "admin")
    comment = group = list = nil
    monter_projet(hub: elsewhere, createur: @autre) do |p|
      _, message = poser_message(p, @autre)
      comment = Recording.compose!(bucket: p, creator: @autre, parent: message, recordable: Comment.new(body: "Secret"), title: "Secret")
      todoset = p.install_tool!(kind: "todoset", creator: @autre).root_recording
      l = Recording.compose!(bucket: p, creator: @autre, parent: todoset, recordable: Todolist.new, title: "Chantier")
      group = Recording.compose!(bucket: p, creator: @autre, parent: l, recordable: TodoGroup.new, title: "Taille")
    end
    session_a = session_academy!(hub: elsewhere, user: @autre)
    list = Current.set(user: @autre, hub: elsewhere) { session_a.install_tool!(kind: "participant_list", name: "Participants", creator: @autre).root_recording }

    [ comment, group, list ].each do |item|
      get "/open/recording/#{item.id}"
      assert_response :not_found, item.recordable_type
      assert_not_equal elsewhere.id, session[:hub_id], item.recordable_type
    end
  end
end
