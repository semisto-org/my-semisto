require "application_system_test_case"

# Phase 16 : la lentille Finances dans un vrai navigateur. Depuis F8, ses
# écrans sont en v2 (/app/finances) ; l'adresse v1 y mène.
#   • ISC-1543 : « Et si… ? » — le curseur déplace la marge avant le seuil, sans
#     rien enregistrer.
#   • ISC-1515 : à 390 px, aucun écran ne défile de côté.
class FinancioTest < ApplicationSystemTestCase
  include FinancioTestHelper

  SCREENS = %w[/app/finances /app/finances/treasury /app/finances/ledger /app/finances/records /app/finances/poles
               /app/finances/mileage /app/finances/semos /app/finances/decide /app/finances/costs-and-budget /app/finances/method].freeze

  # Le curseur est un champ contrôlé par React : sa valeur passe par le setter
  # natif, puis l'événement que React écoute.
  def glisser(curseur, valeur)
    page.execute_script(<<~JS, curseur, valeur.to_s)
      const [el, v] = arguments
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(el, v)
      el.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @world = build_financio_world!(@hub, @user)
    financio_grant!(@user, @hub)
  end

  test "« Et si… ? » : une recette en plus relève la marge, et rien n'est enregistré" do
    sign_in_as @user
    visit financio_decide_path
    assert_current_path "/app/finances/decide", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-simulator]", wait: ATTENTE_SERVEUR
    marge = find("[data-testid=finances-simulator-margin] output")
    avant = marge.text
    assert_no_difference -> { @hub.expenses.count + @hub.revenues.count } do
      glisser(find("[data-testid=finances-simulator-extra]"), 15_000)
      assert_no_selector "[data-testid=finances-simulator-margin] output", exact_text: avant, wait: ATTENTE_SERVEUR
    end
    assert_equal "ok", find("[data-testid=finances-simulator-margin]")["data-state"]
    screenshot_responsive("financio-decider")
  end

  test "Semos : le tableau de bord du pilotage, des totaux sans aucun solde individuel" do
    travel_to Time.zone.local(2026, 10, 10, 12, 0) do
      @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 9, 1)))
      SemosAccount.ensure_for!(@hub)
    end
    emission = SemosAccount.system!(@hub, :emission)
    travel_to Time.zone.local(2026, 9, 20, 12, 0) do
      wallet = Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
      Semos::Ledger.post!(debit: emission, credit: wallet, amount_cents: 1_200, kind: "volunteer_grant")
      Semos::Ledger.post!(debit: emission, credit: SemosAccount.system!(@hub, :community_pot), amount_cents: 750, kind: "invoice_fee")
    end
    travel_to(Time.zone.local(2026, 10, 1, 3, 30)) { Semos::MonthEnd.run! }

    sign_in_as @user
    visit financio_semos_path
    assert_selector "[data-testid=finances-semos-circulation]", text: "16,49 Semos", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=finances-semos-pot]", text: "7,5 Semos"
    assert_selector "[data-testid=finances-semos-month]", minimum: 2
    screenshot_responsive("financio-semos")
  end

  test "à 390 px, aucun écran de la lentille ne défile de côté" do
    # Une seconde voiture le même jour sur la même mission : sans elle, le
    # tableau « Plusieurs voitures, même mission » ne s'affiche pas et sa
    # largeur n'est jamais mesurée.
    financio_timesheet!(@world[:project], user: users(:two), hours: 3, on: Date.current - 10, km: 80)
    sign_in_as @user
    en_mobile do
      SCREENS.each do |screen|
        visit screen
        assert_selector "[data-testid=finances-nav]", wait: ATTENTE_SERVEUR
        # le contenu, pas seulement le cadre (Semos fermés : une phrase, sans titre)
        assert_selector "main#contenu h2, [data-testid=finances-semos-not-open]", wait: ATTENTE_SERVEUR
        largeurs = page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
        assert largeurs[0] <= largeurs[1], "#{screen} déborde : scrollWidth #{largeurs[0]} > innerWidth #{largeurs[1]}"
        assert_empty page.evaluate_script(hors_du_panneau("main#contenu")), "#{screen} : un bloc sort de sa carte"
      end
    end
  end

  # Plus fin que « la page ne défile pas » : un enfant de grille sans piste
  # `minmax(0, 1fr)`, ou un tableau aux en-têtes en capitales espacées, prend la
  # largeur de son contenu et sort de sa CARTE sans jamais faire défiler la page.
  # Vu deux fois le 28/09 : le Reporting design (une dépense au long libellé,
  # 340 px dans 318) puis, en prod seulement, Déplacements (328 px dans 278) et
  # les barres mensuelles d'En bref (9 mois × 26 px + espacements). La mesure
  # se fait donc contre le bord de la carte la plus proche (`rounded-2xl`), à
  # défaut celui du panneau — et un conteneur qui défile ou rogne absout ce
  # qu'il contient : c'est le geste voulu pour les grands tableaux.
  # Le panneau : `main > [data-panel]` pour un écran Rails, `main#contenu` en v2.
  def hors_du_panneau(panneau) = HORS_DU_PANNEAU.sub("PANNEAU", panneau)

  HORS_DU_PANNEAU = <<~JS.freeze
    (() => {
      const panel = document.querySelector("PANNEAU")
      if (!panel) return []
      const out = []
      panel.querySelectorAll("*").forEach(e => {
        const r = e.getBoundingClientRect()
        if (r.width === 0) return
        let box = null
        for (let p = e.parentElement; p && p !== panel; p = p.parentElement) {
          if (["auto", "scroll", "hidden"].includes(getComputedStyle(p).overflowX)) return
          if (!box && /\\brounded-2xl\\b/.test(String(p.className))) box = p
        }
        const edge = (box || panel).getBoundingClientRect().right
        if (r.right > edge + 0.5) out.push(`${e.tagName}.${String(e.className).slice(0, 60)} → ${Math.round(r.right)} > ${Math.round(edge)}`)
        // Le TEXTE aussi : un mot trop long pour sa boîte (« CONTRIBUTION » en
        // capitales espacées, 112 px dans 84) déborde sans que la boîte bouge.
        // Seulement pour une feuille : le débord d'une boîte enfant est mesuré
        // au-dessus, contre sa carte (la barre d'onglets v2 déborde exprès
        // dans la marge du panneau pour défiler jusqu'au bord).
        const cs = getComputedStyle(e)
        if (cs.display !== "inline" && cs.overflowX === "visible" && e.children.length === 0 && e.clientWidth > 0 && e.scrollWidth > e.clientWidth + 1)
          out.push(`${e.tagName}.${String(e.className).slice(0, 60)} : texte ${e.scrollWidth} > ${e.clientWidth}`)
      })
      return out.slice(0, 5)
    })()
  JS

  test "à 390 px, le Reporting d'un projet de design reste dans son panneau, même avec un long libellé" do
    longue = @hub.expenses.create!(name: "Plants, tuteurs, protections anti-chevreuils et fournitures du chantier — deuxième saison",
                                   amount_excl_vat_cents: 12_345, vat_rate: "0", status: "paid", invoice_date: Date.current - 2)
    longue.allocations.create!(project: @world[:project], amount_cents: 12_345)
    sign_in_as @user
    en_mobile do
      visit project_reporting_path(@world[:project], ancienne: 1)
      assert_selector "[data-testid=reporting-design-money]"
      assert_empty page.evaluate_script(hors_du_panneau("main > [data-panel]"))
    end
  end
end
