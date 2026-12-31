require "application_system_test_case"

# 7b.4-V1 T7d (ISC-502) — le temps réel à DEUX sessions : la présence de
# l'autre s'affiche, sa mutation apparaît sans rechargement, son curseur se
# voit. Cable `async` en test : les deux navigateurs parlent au même process.
class ConceptioPresenceTest < ApplicationSystemTestCase
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = @one.memberships.order(:created_at, :id).first.hub
    [ @one, @two ].each do |user|
      Membership.find_or_create_by!(user: user, hub: @hub) { |m| m.role = "member" }
      InterfaceGrant.find_or_create_by!(user: user, hub: @hub, interface: "conceptio")
    end
    # La session s'ouvre sur le PREMIER hub du user : @two ne garde que le hub
    # du design, sinon sa session démarre ailleurs et l'éditeur est hors champ.
    Membership.where(user: @two).where.not(hub: @hub).destroy_all
    @design = Project.create!(hub: @hub, name: "Jardin-forêt duo", kind: "design", creator: @one, access: "all_access")
    @design.project_memberships.find_or_create_by!(user: @one)
    @design.project_memberships.find_or_create_by!(user: @two)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @one).root_recording
  end

  test "two sessions: presence, a live mutation and a live cursor (ISC-502)" do
    sign_in_as @one
    visit project_conception_editor_path(@design)
    assert_selector "[data-testid=presence-bar]", visible: :all

    using_session(:deuxieme) do
      sign_in_as @two
      visit project_conception_editor_path(@design)
      assert_selector "[data-testid=presence-bar]", visible: :all
    end

    # 1 — la présence : la session active voit l'avatar de l'autre. (La
    # réciproque est le MÊME code des deux côtés ; un navigateur headless
    # INACTIF throttle ses timers, on n'assert donc que depuis la session
    # pilotée — la symétrie est structurelle.)
    assert_selector "[data-presence-user='#{@two.id}']", wait: 10

    # 2 — une mutation de l'autre apparaît SANS rechargement : la session 2
    # trace un patch par ses propres formulaires (vrai POST navigateur).
    using_session(:deuxieme) do
      # `~=` ET NON `=` : `data-controller` est une LISTE DE MOTS, et l'élément
      # racine de l'éditeur en porte deux depuis #752 (« concept-canvas
      # surveying »). Un sélecteur d'égalité stricte a donc cessé de matcher le
      # jour où un second contrôleur s'est posé là — sans que rien de l'éditeur
      # ne soit cassé (#1190). `test/selecteurs_de_controleur_test.rb` le garde.
      page.execute_script(<<~JS)
        const c = document.querySelector('[data-controller~=concept-canvas]')
        c.querySelector('[data-concept-canvas-target=patchVertices]').value = JSON.stringify([[0.2,0.2],[0.6,0.2],[0.6,0.6]])
        c.querySelector('[data-concept-canvas-target=patchForm]').requestSubmit()
      JS
      assert_selector "[data-testid=editor-toast]", text: "Patch tracé : compose-le"
    end
    patch_rec = @concept.children.active.where(recordable_type: "Patch").first
    assert patch_rec, "le patch de la session 2 est en base"
    assert_selector "[data-patch-id='#{patch_rec.id}']", wait: 10 # session 1, sans reload

    # 3 — le curseur de l'autre se voit, nommé.
    #
    # On RÉPÈTE la rafale jusqu'à ce que le curseur apparaisse, borné. Une rafale
    # unique est un coup qui se perd : si elle part avant que l'abonnement Cable de
    # la session 1 soit confirmé, le message n'a personne à qui arriver et rien ne
    # le rejouera. Attendre plus longtemps n'y change rien — il faut réémettre.
    #
    # Ce n'est pas la famille des oracles faibles : `data-cursor-user` n'existe
    # bien qu'APRÈS l'action. C'est l'action elle-même qui devait être répétable.
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_SERVEUR
    seen = false
    until seen
      using_session(:deuxieme) do
        page.execute_script(<<~JS)
          const svg = document.querySelector('[data-concept-canvas-target=svg]')
          const b = svg.getBoundingClientRect()
          for (let i = 0; i < 4; i++) {
            svg.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, clientX: b.x + b.width/2 + i, clientY: b.y + b.height/2 }))
          }
        JS
      end
      seen = has_selector?("[data-cursor-user='#{@two.id}']", wait: 1)
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit
    end
    assert seen, "le curseur de l'autre session n'est jamais apparu, malgré des rafales répétées"
  end
end
