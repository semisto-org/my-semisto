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
      projet = Project.create!(hub: hub, name: "Verger des types", kind: "circle", creator: createur, access: "invite_only")
      projet.project_memberships.create!(user: createur)
      yield projet
    end
  end

  def poser_message(projet, createur)
    tableau = projet.install_tool!(kind: "message_board", creator: createur).root_recording
    message = Recording.compose!(bucket: projet, creator: createur, parent: tableau, recordable: Message.new, title: "Annonce")
    [ tableau, message ]
  end

  test "un commentaire s'ouvre dans le fil de son message, à son ancre" do
    commentaire = projet = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      projet = p
      _, message = poser_message(p, @moi)
      commentaire = Recording.compose!(bucket: p, creator: @moi, parent: message, recordable: Comment.new(body: "Bravo"), title: "Bravo")
    end
    get "/ouvrir/recording/#{commentaire.id}"
    assert_redirected_to "/app/projects/#{projet.id}/messages/#{commentaire.parent_id}#comment-#{commentaire.id}"
    assert_equal @hub.id, session[:hub_id]
  end

  test "un commentaire d'un élément sans écran React garde sa page v1 : pas d'ancre vers le vide" do
    cible = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      palette = p.install_tool!(kind: "palette", creator: @moi).root_recording
      cible = Recording.compose!(bucket: p, creator: @moi, parent: palette, recordable: Comment.new(body: "Teinte"), title: "Teinte")
    end
    assert_nil LienV2.app_path(cible)
  end

  test "un groupe de tâches s'ouvre sur la page de sa liste" do
    groupe = liste = projet = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      projet = p
      todoset = p.install_tool!(kind: "todoset", creator: @moi).root_recording
      liste = Recording.compose!(bucket: p, creator: @moi, parent: todoset, recordable: Todolist.new, title: "Chantier")
      groupe = Recording.compose!(bucket: p, creator: @moi, parent: liste, recordable: TodoGroup.new, title: "Taille")
    end
    get "/ouvrir/recording/#{groupe.id}"
    assert_redirected_to "/app/projects/#{projet.id}/todolists/#{liste.id}"
  end

  test "les éléments d'une session Academy s'ouvrent sur la page React de la session" do
    session_a = session_academy!(hub: @hub, user: @moi)
    liste = Current.set(user: @moi, hub: @hub) { session_a.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording }
    categorie = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: session_a, creator: @moi, parent: liste, recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 9000), title: "Plein tarif")
    end
    [ liste, categorie ].each do |element|
      get "/ouvrir/recording/#{element.id}"
      assert_redirected_to "/app/academy/sessions/#{liste.id}", element.recordable_type
    end
  end

  test "un outil Participants d'un projet ordinaire s'ouvre sur son écran React" do
    liste = nil
    projet = nil
    monter_projet(hub: @hub, createur: @moi) do |p|
      projet = p
      liste = p.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    end
    assert_equal "/projects/#{projet.id}/participants/#{liste.id}", LienV2.app_path(liste)
    get "/ouvrir/recording/#{liste.id}"
    assert_redirected_to "/app/projects/#{projet.id}/participants/#{liste.id}"
  end

  test "la fiche d'un contact est clée par l'id du contact, pas par celui du recording" do
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Camille", last_name: "Exemple")
    recording = contact.recording_for_spine
    assert_equal "/contacts/#{contact.id}", LienV2.app_path(recording)
    assert_equal "/app/contacts/#{contact.id}", LienV2.app_url_path(recording)
  end

  test "un commentaire, un groupe ou une session d'un hub dont je ne suis pas membre : 404, sans fuite" do
    ailleurs = hubs(:catalunya)
    memberships(:one_catalunya).delete
    ailleurs.memberships.create!(user: @autre, role: "admin")
    commentaire = groupe = liste = nil
    monter_projet(hub: ailleurs, createur: @autre) do |p|
      _, message = poser_message(p, @autre)
      commentaire = Recording.compose!(bucket: p, creator: @autre, parent: message, recordable: Comment.new(body: "Secret"), title: "Secret")
      todoset = p.install_tool!(kind: "todoset", creator: @autre).root_recording
      l = Recording.compose!(bucket: p, creator: @autre, parent: todoset, recordable: Todolist.new, title: "Chantier")
      groupe = Recording.compose!(bucket: p, creator: @autre, parent: l, recordable: TodoGroup.new, title: "Taille")
    end
    session_a = session_academy!(hub: ailleurs, user: @autre)
    liste = Current.set(user: @autre, hub: ailleurs) { session_a.install_tool!(kind: "participant_list", name: "Participants", creator: @autre).root_recording }

    [ commentaire, groupe, liste ].each do |element|
      get "/ouvrir/recording/#{element.id}"
      assert_response :not_found, element.recordable_type
      assert_not_equal ailleurs.id, session[:hub_id], element.recordable_type
    end
  end
end
