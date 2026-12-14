require "application_system_test_case"

# Le fil partagé `shared/_activity_feed` — régression du bug signalé par
# Michael : chaque ligne affichait « … a mis à jour Recording » (nom de classe
# brut) au lieu du TYPE humanisé FR + le TITRE de l'élément.
#
# ISC-883 (#1031) — CE BANC A CHANGÉ DE SURFACE, il n'a pas changé d'objet. Il
# lisait le bloc « Activité du compte » de l'accueil ; ce bloc est parti sur
# décision de Michael (2026-09-02) et on atteint le fil par le lien
# « Activité ». Le PARTIAL, lui, n'est pas supprimé : la fiche de conception
# (`concepts/show`) le rend aussi, la page de dossier étant passée à l'écran React. Le banc se pose
# donc sur la fiche de conception, et il fait par la même occasion la preuve de
# non-régression que demande ISC-883 : le fil partagé vit toujours, rendu, avec
# ses libellés FR.
#
# Peuple plusieurs types de recordables ET plusieurs actions, puis vérifie le
# rendu et capture le bloc (desktop + mobile) pour la PR.
class ActivityFeedLabelsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.ensure_default_poles!

    @folder = @hub.folders.create!(name: "Chantiers 2026")
    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design",
                               creator: @user, pole: @hub.poles.first, folder: @folder,
                               description: "Conception du jardin-forêt pédagogique.")
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: users(:two))

    # Un recordable + un Event journalisé par (type, action), horodatage échelonné
    # pour un ordre stable dans le feed.
    specs = [
      [ Document.new, "Guide de plantation",   "updated",   1 ],
      [ Todo.new,     "Commander les tuteurs", "created",   2 ],
      [ Message.new,  "Bienvenue au chantier", "commented", 3 ]
    ]
    specs.each do |recordable, title, action, hours|
      rec = Recording.compose!(bucket: @project, creator: @user, recordable: recordable, title: title)
      Event.create!(actor: @user, bucket: @project, target: rec, action: action,
                    created_at: hours.hours.ago)
    end
  end

  test "le feed d'activité rend le type humanisé FR + le titre, jamais « Recording »" do
    sign_in_as @user
    visit conception_tool_path(@project, creator: @user)

    assert_selector "h1", wait: ATTENTE_SERVEUR
    block = find("[data-testid=design-activity-feed]")

    within(block) do
      assert_text "a mis à jour"
      assert_text "le document"
      assert_text "Guide de plantation"

      assert_text "a créé"
      assert_text "la tâche"
      assert_text "Commander les tuteurs"

      assert_text "a commenté"
      assert_text "le message"
      assert_text "Bienvenue au chantier"

      assert_no_text "Recording"
    end

    screenshot_responsive("night-activity-labels")
    screenshot_fullpage("night-activity-labels-conception")
  end

  # Retour Michael 2026-07-11 : les événements portail / impersonation My Semisto
  # (cible = Contact, rangé dans le HQ) affichaient un mix clé + FR (« my
  # semisto.portal disabled ») et un contexte trompeur (« Base de connaissances »),
  # sans lien. Ils doivent lire en FR, montrer « Annuaire », et lier la fiche.
  test "événement portail My Semisto (contact) : phrase FR, contexte « Annuaire », ligne cliquable" do
    contact = nil
    Current.set(user: @user) do
      contact = Contact.create!(hub: @hub, kind: "person", first_name: "Bastien",
                                last_name: "Delcourt", email: "bastien.delcourt@example.org")
    end
    rec = contact.reload.recording
    rec.record_event!(actor: @user, action: "my_semisto.portal_enabled")
    # Un contact est rangé dans le QG du hub, hors dossier : l'événement est
    # rattaché au projet du dossier pour que la page qui porte le fil partagé le
    # rende. Ce que ce banc mesure est le LIBELLÉ de la ligne — le contexte
    # « Annuaire » d'un Contact ne dépend pas de son bucket (`activity_helper`),
    # c'est justement ce qu'il vérifie.
    Event.where(target: rec).order(:created_at).last
         .update!(created_at: 10.minutes.ago, bucket: @project)

    sign_in_as @user
    visit conception_tool_path(@project, creator: @user)
    assert_selector "h1", wait: ATTENTE_SERVEUR
    block = find("[data-testid=design-activity-feed]")

    within(block) do
      assert_text "a activé l'accès My Semisto de"
      assert_text "Bastien DELCOURT"
      assert_text "Annuaire"
      assert_no_text "Base de connaissances"
      assert_no_text "portal"
      # Parité Basecamp art. 1162 — la ligne renvoie vers la fiche Contacto.
      assert_selector "a[href='#{contacto_contact_path(contact)}']"
    end

    screenshot_responsive("night-activity-my-semisto")
  end
end
