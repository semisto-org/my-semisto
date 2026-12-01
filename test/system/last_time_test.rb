require "application_system_test_case"

# Phase 12 T6 — « LA DERNIÈRE FOIS » au navigateur, l'histoire entière.
#
# C'est la tranche qui donne une mémoire à une réunion récurrente, et ce banc
# la raconte de bout en bout, dans l'ordre où on la vit :
#
#   1. une édition de juin où l'on a relevé six actions — certaines réglées en
#      séance, une promue et terminée, trois restées ouvertes ;
#   2. trois mois plus tard, sur l'édition de septembre, l'encart remonte
#      l'essentiel du compte rendu et le BILAN PAR PERSONNE en barres — jamais
#      la liste brute (D5) ;
#   3. je clique sur une personne : sa modale s'ouvre SANS que je quitte la
#      page (D14), et dit l'état de chacune de ses actions ;
#   4. je reprends une action restée ouverte : elle apparaît dans le relevé de
#      l'édition courante, marquée « Reprise de la dernière fois », et le
#      bouton devient « Reprise ».
#
# Sert aussi de banc de captures pour la PR (desktop + mobile).
class LastTimeTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub courant d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que meeting_mode_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two) # membre simple : c'est LUI qui vit la scène
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording

    @juin = editer!("Semisto Day — été", 90.days.ago)
    @recording = recording_de("Semisto Day — automne", 2.days.from_now)
    @septembre = @recording.recordable
  end

  def recording_de(titre, quand)
    recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: quand, meeting_type: @type),
                                   title: titre)
    recording.recordable.designate_organizers!([ @orga.id ])
    recording.recordable.designate_participants!([ @orga.id, @lecteur.id ])
    recording
  end

  def editer!(titre, quand) = recording_de(titre, quand).recordable

  def action!(body, owner: nil)
    @juin.meeting_actions.create!(body: body, created_by: @orga, owner: owner)
  end

  # Un projet à to-dos, pour prouver le cas « promue puis TERMINÉE » : soldée
  # sans avoir jamais été réglée en séance.
  def liste_cible
    @liste_cible ||= begin
      projet = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle",
                               creator: @orga, access: "all_access")
      todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
      Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                         recordable: Todolist.new, title: "Aménagements")
    end
  end

  # L'édition de juin telle qu'on l'a vraiment vécue : un compte rendu, six
  # actions, trois états.
  def juin_vecu!
    @juin.update!(minutes: "<p>Compte rendu du Semisto Day d'été.</p><ul>" \
                           "<li>Le cursus 2026-2027 est lancé — 14 inscrits, objectif 20 pour la rentrée.</li>" \
                           "<li>La pépinière déménage vers la parcelle sud à l'automne.</li>" \
                           "<li>Décision : les Semisto Days restent trimestriels.</li></ul>")
    action!("Recompter la caisse du bar", owner: @lecteur).settle!
    action!("Renvoyer le lien de l'album photo", owner: @lecteur).settle!
    # Celle-ci a été PROMUE en vrai to-do (T5), et le to-do a été coché depuis :
    # elle est soldée sans être « réglée en séance ». C'est le cas qui compte.
    promue = action!("Relancer les inscriptions du cursus", owner: @orga)
    promue.promote!(by: @orga, todolist_recording_id: liste_cible.id).recordable.complete!(by: @orga)
    @ouverte_lecteur = action!("Écrire le protocole d'accueil des stagiaires", owner: @lecteur)
    @ouverte_orga = action!("Planifier la fête d'inauguration de la parcelle sud", owner: @orga)
    action!("Chiffrer l'irrigation de la parcelle sud")
  end

  test "trois mois plus tard : le bilan par personne, le détail en modale, la reprise en un geste" do
    juin_vecu!

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)

    # ── L'encart (ISC-810) ────────────────────────────────────────────────────
    assert_selector "[data-testid=last-time]", text: /la dernière fois/i, wait: ATTENTE_SERVEUR
    # ISC-1090 (#1173) — UN RÉSUMÉ, en paragraphes. Plus de puces : le compte
    # rendu de juin n'en a qu'un, de paragraphe, et c'est lui qu'on lit.
    assert_no_selector "[data-testid=last-time-highlights]"
    assert_selector "[data-testid=last-time-summary] p", count: 1
    assert_selector "[data-testid=last-time-summary]", text: /Compte rendu du Semisto Day d'été/

    # LE BILAN, agrégé — jamais les six lignes. Le lecteur porte 3 actions dont
    # 2 soldées ; l'orga 2 dont 1 ; une action n'a pas de porteur.
    assert_selector "[data-testid=last-time-tally-row]", count: 3
    assert_selector "[data-testid=last-time-tally-count]", text: "2 faites sur 3"
    # « 1 faite sur 2 » pour l'orga : son action promue a été TERMINÉE en to-do,
    # et le bilan le compte comme soldée sans qu'elle ait été réglée en séance.
    assert_selector "[data-testid=last-time-tally-count]", text: "1 faite sur 2"
    assert_selector "[data-testid=last-time-tally-open]", text: "1 ouverte", count: 3
    # Les actions SOLDÉES ne sont écrites nulle part : c'est un bilan, pas une liste.
    assert_no_text "Recompter la caisse du bar"
    # SEULES les trois ouvertes sont listées en clair.
    assert_selector "[data-testid=last-time-outstanding-row]", count: 3
    assert_selector "[data-testid=last-time-outstanding-body]", text: "Écrire le protocole d'accueil des stagiaires"
    screenshot_fullpage("reunions-t6-la-derniere-fois")

    # ── Le détail par personne, en modale (D14) ──────────────────────────────
    js_click "[data-testid=last-time-tally-row][href$='/people/#{@lecteur.id}']"
    assert_selector "dialog[data-testid=last-time-person-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=last-time-person-action]", count: 3
    assert_selector "[data-testid=last-time-person-state][data-state=done_inline]", count: 2, text: "Réglée en séance"
    assert_selector "[data-testid=last-time-person-state][data-state=outstanding]", count: 1, text: "Encore ouverte"
    # On n'a PAS quitté la page : la fiche de septembre est toujours dessous.
    assert_selector "[data-testid=event-title]", text: "Semisto Day — automne", visible: :all
    screenshot_fullpage("reunions-t6-detail-personne")

    js_click "[data-testid=last-time-person-close]"
    assert_no_selector "dialog[data-testid=last-time-person-modal][open]", wait: ATTENTE_SERVEUR

    # ── La reprise (ISC-817) ─────────────────────────────────────────────────
    # `js_submit` et pas un clic : un clic headless se perd par intermittence
    # (garde maison, cf. application_system_test_case).
    js_submit "form[action$='/carry/#{@ouverte_lecteur.id}'] [data-testid=last-time-carry]"

    # La ligne naît dans le relevé de l'édition COURANTE, marquée de sa
    # provenance — sans que la page ait bougé.
    assert_selector "[data-testid=meeting-action-body]", text: @ouverte_lecteur.body, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-action-carried]", text: "Reprise de la dernière fois"
    # Et l'encart le dit : « Reprendre » a cédé la place à « Reprise ».
    assert_selector "[data-testid=last-time-carried]", count: 1, wait: ATTENTE_SERVEUR

    reprise = MeetingAction.find_by!(schedule_entry_id: @septembre.id, carried_from_id: @ouverte_lecteur.id)
    assert_equal @lecteur.id, reprise.owner_id, "le porteur voyage avec l'action"
    assert_equal @lecteur, reprise.created_by
    screenshot_fullpage("reunions-t6-reprise")

    # ── « Tout reprendre » solde le reste ────────────────────────────────────
    js_submit "[data-testid=last-time-carry-all]"
    assert_selector "[data-testid=last-time-carried]", count: 3, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=last-time-carry]"
    assert_eventually(3) { MeetingAction.where(schedule_entry_id: @septembre.id).count }
  end

  test "rien à se rappeler : pas d'encart du tout sur la première édition" do
    juin_vecu!
    sign_in_as @lecteur
    visit schedule_entry_path(@juin.recording)

    assert_selector "[data-testid=event-title]", text: "Semisto Day — été", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=last-time]"
  end

  # Un libellé LONG ne casse plus la ligne (retour Michael, 2026-10-05) : il
  # passait SOUS le rond, et le porteur tombait seul sur une troisième ligne.
  # Le libellé revient maintenant à la ligne À CÔTÉ du rond, le porteur le suit,
  # et le bouton « Reprendre » reste à droite — desktop comme téléphone.
  test "un libellé long revient à la ligne à côté du rond, porteur et bouton compris" do
    juin_vecu!
    @longue = action!("Prendre en charge la visite Terre & Conscience (Muriel) : proposer des dates, " \
                      "faire le point sur la mini forêt-jardin et préparer une proposition de suite / co-gestion",
                      owner: @lecteur)

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=last-time-outstanding-row]", count: 4, wait: ATTENTE_SERVEUR

    assert_ligne_tient = lambda do |vue|
      g = page.evaluate_script(<<~JS, @longue.body)
        (function(body) {
          const row = [...document.querySelectorAll("[data-testid=last-time-outstanding-row]")]
            .find(r => r.querySelector("[data-testid=last-time-outstanding-body]").textContent.trim() === body);
          const r = el => el.getBoundingClientRect();
          const rond = r(row.querySelector("svg"));
          const texte = r(row.querySelector("[data-testid=last-time-outstanding-body]"));
          const bouton = r(row.querySelector("[data-testid=last-time-carry]"));
          const lignes = row.querySelector("[data-testid=last-time-outstanding-body]").getClientRects().length;
          return { rondDroite: rond.right, rondHaut: rond.top, texteGauche: texte.left, texteHaut: texte.top,
                   boutonGauche: bouton.left, texteDroite: texte.right, lignes: lignes };
        })(arguments[0])
      JS
      assert_operator g["lignes"], :>, 1, "#{vue} : le libellé long doit revenir à la ligne"
      assert_operator g["texteGauche"], :>=, g["rondDroite"], "#{vue} : le libellé reste à droite du rond"
      assert_in_delta g["rondHaut"], g["texteHaut"], 6, "#{vue} : rond et première ligne sur la même hauteur"
      assert_operator g["boutonGauche"], :>=, g["texteDroite"], "#{vue} : « Reprendre » reste à droite du texte"
    end

    assert_ligne_tient.call("desktop")
    capturer_encore_ouvertes!("reunions-encore-ouvertes-libelle-long-desktop")
    en_mobile do
      assert_ligne_tient.call("mobile")
      capturer_encore_ouvertes!("reunions-encore-ouvertes-libelle-long-mobile")
    end
  end

  def capturer_encore_ouvertes!(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.execute_script("document.querySelector('[data-testid=last-time-outstanding]').scrollIntoView({block: 'center'})")
    cadre = page.evaluate_script(<<~JS)
      (function() {
        const b = document.querySelector("[data-testid=last-time-outstanding]").parentElement.getBoundingClientRect();
        return { x: b.left + window.scrollX - 12, y: b.top + window.scrollY - 12, width: b.width + 24, height: b.height + 24 };
      })()
    JS
    capturer_cadre!(dir.join("#{nom}.png").to_s, cadre.transform_keys(&:to_s))
  end
end
