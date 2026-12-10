require "application_system_test_case"

# #742 — le geste RÉEL : ouvrir le panneau « Mon activité » depuis la My Bar,
# filtrer dedans, suivre un lien. Le contrat DOM est couvert par l'intégration ;
# ici on vérifie que le panneau s'ouvre pour de bon, que le filtre vivant ne
# ferme pas le panneau sous les doigts, et que les liens mènent où ils disent.
class MyActivityTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Semis de printemps")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
    Event.delete_all
    @todo.comment!(creator: @user, body: "<div>Il faut trier avant la pluie de jeudi</div>")
    Event.create!(bucket: @project, target: @list, actor: @user, action: "created", created_at: 12.days.ago)
    # Un SECOND événement le même jour : c'est le seul cas où le filet vertical
    # de la frise se rend (sous la dernière puce d'une journée, il pendrait dans
    # le vide). Sans lui, on ne vérifierait jamais qu'il existe.
    # `1.minute.ago`, pas `3.hours.ago` : lancé entre minuit et 3 h, « il y a
    # 3 heures » tombait HIER — une entrée par jour, aucun filet, test rouge la nuit.
    Event.create!(bucket: @project, target: @list, actor: @user, action: "updated", created_at: 1.minute.ago)
    sign_in_as @user
  end

  # Le déclencheur du panneau est dans la My Bar fixe, en bas : on l'amène à
  # l'écran avant de cliquer, comme le ferait une vraie main.
  # #1350 — c'est `js_click` : il amène l'élément à l'écran, VÉRIFIE que c'est
  # bien lui qui reçoit les clics à cet endroit (#1073), puis dispatche — et il
  # refait la capture si le nœud meurt entre les deux (#1344).
  def ouvrir_le_panneau
    js_click "[data-testid=tray-toggle-my-activity]"
    assert_selector "[data-testid=my-activity-timeline]", visible: true, wait: ATTENTE_SERVEUR
  end

  test "le panneau s'ouvre et rend la frise du relevé : badge du jour, extrait, silence" do
    visit root_path(ancienne: 1)
    ouvrir_le_panneau
    assert_selector "[data-testid=my-activity-day-badge]", text: /AUJOURD'HUI/i
    assert_selector "[data-testid=my-activity-entry]", minimum: 1
    assert_text "Il faut trier avant la pluie de jeudi"     # l'extrait sous la phrase
    assert_selector "[data-testid=my-activity-silence]"      # le trou de 12 jours
    # Le filet vertical de la ligne de temps : présent entre deux puces du même
    # jour, absent sous la dernière. Deux entrées aujourd'hui, donc un filet.
    filets = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('[data-testid=my-activity-entry]'))
        .map(li => {
          const rule = li.querySelector('span > span.absolute')
          return rule ? getComputedStyle(rule).display !== 'none' : false
        })
    JS
    assert_includes filets, true, "aucun filet de ligne de temps rendu"
    screenshot_fullpage("742-tray-mon-activite")
  end

  test "le filtre du panneau réduit la frise SANS refermer le panneau" do
    visit root_path(ancienne: 1)
    ouvrir_le_panneau
    # Portée à la FRISE : l'accueil porte aussi son propre widget « Activité du
    # compte », où « Trier les graines » figure légitimement.
    frise = find("[data-testid=my-activity-timeline]")
    assert frise.has_text?("Trier les graines")
    fill_in_filter "Semis"
    assert_no_selector "[data-testid=my-activity-timeline]", text: "Trier les graines"
    assert_selector "[data-testid=my-activity-timeline]", text: "Semis de printemps"
    # Le panneau est toujours ouvert : c'est tout l'intérêt du filtre vivant.
    assert_selector "[data-testid=my-activity-timeline]", visible: true
    # Et l'adresse n'a pas été réécrite vers le fragment du panneau.
    assert_no_match(%r{/my/activity/tray}, page.current_url)
  end

  test "« Voir tout » mène à la page complète, qui rend la même frise" do
    visit root_path(ancienne: 1)
    ouvrir_le_panneau
    find("[data-testid=tray-see-all]").click
    assert_current_path my_activity_path
    assert_selector "[data-testid=my-activity-timeline]"
    assert_text "Il faut trier avant la pluie de jeudi"
    screenshot_fullpage("742-page-mon-activite")
  end

  # #1350 — la capture vit sous la reprise partagée : la frise se re-rend à chaque
  # `input`, donc le champ trouvé à la ligne d'avant peut mourir à la ligne d'après.
  def fill_in_filter(terme)
    sur_le_noeud_vivant!("filtre de mon activité") do
      page.execute_script(
        "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true}))",
        find("[data-testid=my-activity-filter]"), terme
      )
    end
  end
end
