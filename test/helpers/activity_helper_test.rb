require "test_helper"

# Journal d'activité — le helper doit rendre le TYPE humanisé FR + le TITRE de
# l'élément, jamais le nom de classe brut « Recording » (bug home #ACTIVITÉ DU
# COMPTE). Couvre les deux formes de cible (Recording vs recordable direct) et
# les fallbacks (cible disparue, sans titre, corbeille).
class ActivityHelperTest < ActionView::TestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.ensure_default_poles!
    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design",
                               creator: @user, pole: @hub.poles.first)
  end

  # Recording d'un recordable + Event journalisé (cible = Recording, via record_event!).
  def recording_event(recordable, title:, action:)
    rec = Recording.compose!(bucket: @project, creator: @user, recordable: recordable, title: title)
    rec.record_event!(actor: @user, action: action)
    Event.where(target: rec).order(:created_at).last
  end

  test "cible Recording : type humanisé FR + titre (document mis à jour)" do
    html = activity_summary(recording_event(Document.new, title: "Guide de plantation", action: "updated"))
    assert_includes html, "a mis à jour"
    assert_includes html, "le document"
    assert_includes html, "Guide de plantation"
    refute_includes html, "Recording", "le nom de classe brut ne doit jamais fuiter"
  end

  test "cible Recording : tâche créée (article féminin)" do
    html = activity_summary(recording_event(Todo.new, title: "Commander les tuteurs", action: "created"))
    assert_includes html, "a créé"
    assert_includes html, "la tâche"
    assert_includes html, "Commander les tuteurs"
  end

  test "cible Recording : message commenté" do
    html = activity_summary(recording_event(Message.new, title: "Bienvenue", action: "commented"))
    assert_includes html, "a commenté"
    assert_includes html, "le message"
    assert_includes html, "Bienvenue"
  end

  test "cible recordable directe (MessageBoard) sans titre → type seul, pas de guillemets" do
    rec = Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: nil)
    e = Event.create!(actor: @user, bucket: @project, target: rec.recordable, action: "updated")
    html = activity_summary(e)
    assert_includes html, "a mis à jour"
    assert_includes html, "le tableau de messages"
    refute_includes html, "«", "aucun titre → pas de guillemets"
    refute_includes html, "MessageBoard"
  end

  test "type connu sans titre → type seul (document sans titre)" do
    html = activity_summary(recording_event(Document.new, title: nil, action: "updated"))
    assert_includes html, "a mis à jour le document"
    refute_includes html, "«"
  end

  test "corbeille : la cible reste résolue proprement (type + titre)" do
    e = recording_event(Document.new, title: "Note archivée", action: "updated")
    e.target.update!(status: "trashed")
    html = activity_summary(e.reload)
    assert_includes html, "le document"
    assert_includes html, "Note archivée"
  end

  test "cible disparue avec target_type conservé → type déduit du target_type" do
    rec = Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: nil)
    e = Event.create!(actor: @user, bucket: @project, target: rec.recordable, action: "updated")
    rec.destroy! # détruit le MessageBoard → l'Event ciblant le recordable est orphelin
    html = activity_summary(Event.find(e.id))
    assert_includes html, "a mis à jour le tableau de messages"
  end

  test "cible totalement indéterminée (Recording orphelin) → fallback « un élément »" do
    e = Event.new(actor: @user, action: "updated", target_type: "Recording", target_id: 0)
    html = activity_summary(e)
    assert_includes html, "a mis à jour un élément"
    refute_includes html, "Recording"
  end

  test "action non mappée → verbe humanisé lisible, jamais brut Recording" do
    e = recording_event(Document.new, title: "X", action: "poked")
    html = activity_summary(e)
    assert_includes html, "poked"
    assert_includes html, "le document"
  end

  test "le titre (donnée utilisateur) est échappé (anti-XSS)" do
    html = activity_summary(recording_event(Document.new, title: "<script>alert(1)</script>", action: "updated"))
    refute_includes html, "<script>"
    assert_includes html, "&lt;script&gt;"
  end

  test "titre très long tronqué" do
    long = "A" * 120
    html = activity_summary(recording_event(Document.new, title: long, action: "updated"))
    assert_includes html, "…"
    refute_includes html, "A" * 120
  end

  # ── Le NOM d'un bloc replié, et ses ACTEURS ─────────────────────────────────
  # #1030 — ces deux règles se prouvaient à travers la frise de l'écran « Toute
  # l'activité », retirée depuis (le résumé y est la seule lecture). Elles
  # servent toujours : « Mon activité » rend les blocs. On les prouve donc sur le
  # helper qui les porte, plutôt que sur l'écran suivant qui les affichera.

  test "un bloc d'actions IDENTIQUES prend leur nom compté" do
    weather = Recording.compose!(bucket: @project, creator: @user, recordable: Message.new, title: "Point météo")
    three = 3.times.map { weather.record_event!(actor: @user, action: "commented") }

    assert_equal I18n.t("activity.group.commented", count: 3), activity_group_label(three)
  end

  # ISC-939 — un mélange d'actions les NOMME, une par une. Avant, il retombait
  # sur le compte muet (« 2 activités ») : on lisait qu'il s'était passé quelque
  # chose, jamais quoi.
  test "un bloc d'actions MÉLANGÉES nomme chaque geste" do
    weather = Recording.compose!(bucket: @project, creator: @user, recordable: Message.new, title: "Point météo")
    # Le fil arrive du plus récent au plus ancien — le libellé, lui, raconte
    # l'histoire dans son sens.
    mix = [ weather.record_event!(actor: @user, action: "commented"),
                weather.record_event!(actor: @user, action: "created") ]

    sentence = activity_group_label(mix)

    assert_equal "1 ajout et 1 commentaire", sentence
    assert_not_includes sentence, "activité", "plus de compte muet sur ce chemin"
  end

  # LE cas de Michael : une tâche ajoutée puis terminée le même jour. Le repli
  # par sujet les réunissait déjà ; il n'en disait rien.
  test "une tâche ajoutée puis terminée le même jour nomme les deux gestes" do
    task = Recording.compose!(bucket: @project, creator: @user, recordable: Todo.new, title: "Commander les tuteurs")
    block = [ task.record_event!(actor: @user, action: "completed"),
             task.record_event!(actor: @user, action: "created") ]

    assert_equal "1 tâche ajoutée et 1 tâche terminée", activity_group_label(block)
  end

  # Le pluriel passe par les règles i18n, jamais par une concaténation : chaque
  # fragment est compté par sa propre clé.
  test "chaque geste porte son propre pluriel" do
    task = Recording.compose!(bucket: @project, creator: @user, recordable: Todo.new, title: "Commander")
    block = [ task.record_event!(actor: @user, action: "completed"),
             task.record_event!(actor: @user, action: "created"),
             task.record_event!(actor: @user, action: "created") ]

    assert_equal "2 tâches ajoutées et 1 tâche terminée", activity_group_label(block)
  end

  # Une tâche ROUVERTE se dit aussi — et en français : l'action n'avait aucun
  # libellé, elle se rendait « reopened ».
  test "une tâche rouverte se lit en français, seule comme en repli" do
    task = Recording.compose!(bucket: @project, creator: @user, recordable: Todo.new, title: "Commander")
    single = task.record_event!(actor: @user, action: "reopened")

    assert_includes activity_summary(single), "a rouvert"
    assert_not_includes activity_summary(single), "reopened"
    assert_equal "1 tâche rouverte", activity_group_label([ single ])
  end

  # ISC-941 — le Hill Chart se nomme, et sa phrase se suffit à elle-même : ni
  # libellé de type, ni « un élément » là où l'instantané n'a pas de titre.
  test "hill_charted se rend « Hill Chart mis à jour », sans type ni titre postiche" do
    todoset = Recording.compose!(bucket: @project, creator: @user, recordable: Todoset.new, title: "To-dos")
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                                  recordable: HillChartSnapshot.new(positions: {}), title: nil)
    sentence = activity_summary(snapshot.record_event!(actor: @user, action: "hill_charted"))

    assert_equal "Hill Chart mis à jour", sentence
    assert_not_includes sentence, I18n.t("activity.untitled")
  end

  # Un verbe qui ne se nominalise pas garde le compte générique : inventer un nom
  # pour chaque verbe produirait des à-peu-près (« 3 transferts d'email dans »).
  test "un verbe sans nom garde le compte générique" do
    weather = Recording.compose!(bucket: @project, creator: @user, recordable: Message.new, title: "Point météo")
    block = 2.times.map { weather.record_event!(actor: @user, action: "forwarded") }

    assert_equal I18n.t("activity.group.default", count: 2), activity_group_label(block)
  end

  test "les acteurs d'un bloc s'agrègent en une phrase, sans doublon" do
    other = users(:two)
    weather = Recording.compose!(bucket: @project, creator: @user, recordable: Message.new, title: "Point météo")
    block = [ weather.record_event!(actor: @user, action: "commented"),
             weather.record_event!(actor: other, action: "commented"),
             weather.record_event!(actor: @user, action: "commented") ]

    sentence = activity_group_actors(block)
    assert_includes sentence, @user.display_name
    assert_includes sentence, other.display_name
    assert_equal 1, sentence.scan(@user.display_name).size, "trois événements, deux personnes — un nom chacune"
  end

  # Au-delà de trois noms, on compte le reste : un bloc n'est pas une liste de
  # présence, les premiers noms suffisent à l'attribution.
  test "au-delà de trois acteurs, le reste se compte" do
    weather = Recording.compose!(bucket: @project, creator: @user, recordable: Message.new, title: "Point météo")
    people = 5.times.map do |i|
      User.create!(full_name: "Personne#{i} Dupont", email_address: "bloc-#{i}@terranova.test", password: "password-bloc-#{i}")
    end
    block = people.map { |g| weather.record_event!(actor: g, action: "commented") }

    sentence = activity_group_actors(block)
    assert_includes sentence, I18n.t("activity.group.more_actors", count: 2)
    assert_not_includes sentence, people.last.display_name
  end

  # ── Événements portail / impersonation My Semisto (cible = Contact) ──────────
  # Retour Michael 2026-07-11 : ces actions affichaient un mix clé + FR
  # (« my semisto.portal disabled ») et un contexte trompeur (« Base de
  # connaissances »). Elles portent sur un contact NOMMÉ → phrase auto-portée
  # (sans « le contact »), contexte « Annuaire », et lien vers la fiche Contacto.

  # Crée un Contact (avec son Recording auto, bucket = HQ) + un Event journalisé.
  def contact_event(action, first: "Bastien", last: "Delcourt")
    Current.user = @user
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last,
                              email: "#{first.downcase}.#{last.downcase}@example.org")
    rec = contact.reload.recording
    rec.record_event!(actor: @user, action: action)
    [ contact, Event.where(target: rec).order(:created_at).last ]
  end

  test "My Semisto portal_enabled : phrase FR auto-portée, jamais de clé brute ni « le contact »" do
    _contact, e = contact_event("my_semisto.portal_enabled", first: "Bastien", last: "Delcourt")
    html = CGI.unescapeHTML(activity_summary(e).to_str)
    assert_includes html, "a activé l'accès My Semisto de"
    assert_includes html, "Bastien DELCOURT" # #1176 (ISC-1104) — l'activité est une surface d'interface
    refute_includes html, "le contact", "phrase auto-portée → pas de libellé de type redondant"
    refute_includes html, "portal", "aucune clé i18n brute ne doit fuiter"
  end

  test "My Semisto portal_disabled : verbe FR correct" do
    _contact, e = contact_event("my_semisto.portal_disabled", first: "Antoine", last: "Delattre")
    html = CGI.unescapeHTML(activity_summary(e).to_str)
    assert_includes html, "a désactivé l'accès My Semisto de"
    assert_includes html, "Antoine DELATTRE" # #1176 (ISC-1104)
    refute_includes html, "disabled"
  end

  test "My Semisto impersonated : « a ouvert My Semisto au nom de » + nom du contact" do
    _contact, e = contact_event("my_semisto.impersonated", first: "Michael", last: "Brasseur")
    html = activity_summary(e)
    assert_includes html, "a ouvert My Semisto au nom de"
    assert_includes html, "Michael BRASSEUR" # #1176 (ISC-1104)
    refute_includes html, "impersonated"
  end

  test "activity_context_label : contact → « Annuaire », pas le bucket de stockage (HQ)" do
    _contact, e = contact_event("my_semisto.portal_enabled")
    assert_equal "Annuaire", activity_context_label(e)
    refute_equal e.bucket&.name, activity_context_label(e), "ne doit pas montrer le projet HQ"
  end

  test "activity_context_label : recordable de projet → nom du projet (bucket)" do
    e = recording_event(Document.new, title: "Guide", action: "updated")
    assert_equal @project.name, activity_context_label(e)
  end

  test "activity_item_path : contact → fiche Contacto (l'annuaire)" do
    contact, e = contact_event("my_semisto.portal_enabled")
    assert_equal contacto_contact_path(contact.id), activity_item_path(e)
  end

  test "activity_item_path : document → sa page dédiée (clée par le Recording)" do
    e = recording_event(Document.new, title: "Guide", action: "updated")
    assert_equal document_path(e.target), activity_item_path(e)
  end

  test "activity_item_path : recordable sans page dédiée → son projet (bucket)" do
    # Un commentaire vit DANS le recording commenté — pas de page à lui.
    # (Todolist a quitté ce test en T-k : sa page existe désormais.)
    e = recording_event(Comment.new(body: "<div>Mot.</div>"), title: nil, action: "created")
    assert_equal project_path(@project), activity_item_path(e)
  end

  test "activity_item_path : une liste a sa page depuis T-k — l'activité y mène" do
    e = recording_event(Todolist.new, title: "Plantation", action: "created")
    assert_equal todolist_path(e.target), activity_item_path(e)
  end

  # ISC-39 — une to-do et une carte ONT une page dédiée : y renvoyer plutôt que sur
  # le projet, sinon un clic depuis l'activité (ou depuis un rapport) fait perdre
  # l'élément qu'on venait consulter.
  test "activity_item_path : to-do → sa page dédiée" do
    e = recording_event(Todo.new, title: "Commander", action: "created")
    assert_equal todo_path(e.target), activity_item_path(e)
  end
end
