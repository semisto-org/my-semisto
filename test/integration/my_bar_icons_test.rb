require "test_helper"

# #741 — la My Bar en ICÔNES (demande Michael du 2026-08-19). Deux défauts se
# soldent d'un coup :
#
#   1. les quatre panneaux portaient déjà une icône, mais SEULEMENT sous 640 px ;
#      au-dessus, la barre alignait sept libellés d'un bord à l'autre ;
#   2. les trois accès simples (Brouillons, Pings, Mes timesheets) étaient du
#      texte sur desktop et ABSENTS du téléphone (`hidden sm:inline`) — un accès
#      qu'on ne peut pas ouvrir de son téléphone n'existe qu'à moitié.
class MyBarIconsTest < ActionDispatch::IntegrationTest
  # #770 — « Mes timesheets » a CHANGÉ DE CAMP : elle était un lien qui quittait
  # la page, elle est devenue un panneau. Elle passe donc de LIENS à ACCES, et
  # les quatre assertions de ce banc (une icône, pas de libellé écrit, `title` +
  # `aria-label`, glyphe distinct et non replié) continuent de porter sur elle —
  # sous l'autre testid.
  ACCES = %w[tasks events bookmarks my-activity notes timesheets].freeze
  # 2026-10-08 — « Brouillons », dernier accès simple, a quitté la barre
  # (demande Michael) : il ne vit plus que dans le menu avatar.
  # #771 — Pings a quitté LIENS sans devenir un panneau : c'est un OUVREUR de la
  # barre latérale (`sidebar-launcher#toggle`), donc un `<button>`. Ses garanties
  # de barre restent exactement les mêmes — une icône, aucun libellé écrit, un
  # `title` et un `aria-label` en FR, un glyphe distinct et non replié — d'où sa
  # présence dans `tous_les_acces` plutôt qu'une exemption.
  OUVREURS = { "my-bar-pings" => "ui.pings_2" }.freeze

  # Les sélecteurs de TOUS les accès de la barre, quelle que soit leur nature.
  def self.tous_les_acces
    ACCES.map { |k| "[data-testid=tray-toggle-#{k}]" } +
      OUVREURS.keys.map { |k| "[data-testid=#{k}]" }
  end

  setup do
    @user = users(:one)
    sign_in_as @user
    post switch_hub_path(hubs(:wallonie))
    get root_path(ancienne: 1)
    assert_response :success
  end

  test "chaque panneau rend une ICÔNE, sans libellé écrit, et garde son nom accessible" do
    ACCES.each do |key|
      declencheur = css_select("[data-testid=tray-toggle-#{key}]").sole
      assert_equal 1, declencheur.css("svg").size, "#{key} : une icône et une seule"
      # Redesign 2026-10-24 (PR 5) — le libellé REVIENT, mais seulement là où il
      # tient (`.tn-my-bar-libelle`, visible dès 1440 px) ; le bouton « Pointer »
      # a son propre mot. Ailleurs la barre reste en icônes, comme le voulait #741.
      ecrit = declencheur.css(".tn-my-bar-libelle").map(&:text).join.strip
      reste = declencheur.text.strip
      if key == "timesheets"
        assert_includes reste, I18n.t("my_bar.pointer")
        # 2026-10-27 (Michael) — « Pointer » s'appelle « Timesheet + ».
        assert_equal "Timesheet +", I18n.t("my_bar.pointer")
      else
        assert_equal ecrit, reste, "#{key} : aucun texte hors du libellé large"
      end
      assert declencheur["title"].present?, "#{key} : title (infobulle)"
      assert declencheur["aria-label"].present?, "#{key} : aria-label (lecteur d'écran)"
    end
  end

  test "« Brouillons » n'est plus une icône de la barre, mais reste dans le menu avatar" do
    assert_select "[data-testid=my-bar-link-drafts]", 0
    assert_select "details a[href=?]", "/app/brouillons", text: /#{I18n.t("my_bar.my_drafts")}/, count: 1
  end

  # #771 — le bouton Pings passe le même examen que les autres. Depuis le
  # 2026-10-05 il redevient un LIEN : il mène à la Messagerie de l'app React (2026-12).
  test "le bouton Pings est une icône nommée en FR qui mène à la Messagerie" do
    OUVREURS.each do |testid, cle_i18n|
      bouton = css_select("[data-testid=#{testid}]").sole
      assert_equal "a", bouton.name, "#{testid} : un lien vers la Messagerie"
      assert_equal Messagerie::Liens.accueil, bouton["href"], "la Messagerie de l'app React"
      assert_equal 1, bouton.css("svg").size, "#{testid} : une icône"
      assert_equal bouton.css(".tn-my-bar-libelle").text.strip, bouton.text.strip,
        "#{testid} : aucun texte hors du libellé large (redesign PR 5)"
      assert_equal I18n.t(cle_i18n), bouton["title"]
      assert_equal I18n.t(cle_i18n), bouton["aria-label"]
      assert_no_match(/\bhidden\b/, bouton["class"].to_s, "#{testid} : pas masqué sous sm")
    end
  end

  test "un glyphe DISTINCT par accès — deux accès ne se confondent pas" do
    glyphes = self.class.tous_les_acces.map { |sel| css_select("#{sel} svg").sole.inner_html }
    assert_equal glyphes.size, glyphes.uniq.size, "deux accès de la barre partagent le même dessin"
  end

  test "aucun glyphe ne retombe sur le repli « activity » de dash_icon" do
    # `dash_icon` rend « activity » quand le nom est inconnu — un gribouillis
    # inexplicable plutôt qu'une erreur. Un nom mal orthographié passerait donc
    # inaperçu ; ici il ne passe plus.
    repli = DashboardHelper::DASH_ICONS["activity"]
    self.class.tous_les_acces.each do |sel|
      assert_not_equal repli, css_select("#{sel} svg").sole.inner_html, "#{sel} : glyphe inconnu, replié sur activity"
    end
  end

  test "les testids des panneaux et le menu avatar ne bougent pas" do
    ACCES.each { |key| assert_select "[data-testid=tray-toggle-#{key}]", 1 }
    assert_select "[data-testid=my-bar-account]"
    assert_select "[data-testid=logout]"
  end

  # 2026-10-24 (Michael) — au survol, « Mes tâches » devenait illisible : la
  # règle globale des liens (`a:not(…):hover`, encre prune soulignée) battait
  # le blanc de `.tn-my-bar-entree:hover`. Prune sur prune. Les liens de la
  # barre portent donc `link-plain`, l'exception prévue par cette règle.
  test "les liens de la barre sombre échappent à l'encre des liens au survol" do
    assert_select "a.tn-my-bar-entree", minimum: 1
    assert_select "a.tn-my-bar-entree:not(.link-plain)", 0
  end

  # 2026-10-27 (Michael) — les Notifications dans la My Bar, à droite de
  # « Timesheet + » : une cloche seule, qui garde son nom accessible.
  test "la cloche des notifications suit « Timesheet + »" do
    rangee = css_select("[data-testid=my-bar] [data-testid=tray-timesheets], [data-testid=my-bar] [data-testid=my-bar-cloche]")
    assert_equal %w[tray-timesheets my-bar-cloche], rangee.map { |n| n["data-testid"] }
    cloche = css_select("[data-testid=my-bar-cloche] [data-testid=cadre-notifications]").sole
    assert_equal 1, cloche.css("svg").size
    assert cloche["title"].present?
  end
end
