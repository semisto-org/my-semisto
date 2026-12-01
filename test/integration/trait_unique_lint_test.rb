require "test_helper"

# Le cliquet du TRAIT UNIQUE — #584.
#
# Sept relevés `getComputedStyle` sur le vrai Basecamp disent la même chose
# (`Reference/Basecamp/VISUAL-SPEC.md` §8 à §14) : **ils ne mettent aucun cadre
# autour d'un bloc de contenu.** Une colonne de card table n'a qu'un dégradé de
# fond, ni bordure ni ombre (§8) ; une liste de to-dos est transparente (§9) ;
# une ligne de message n'a qu'un filet d'1 px (§10) ; une ligne de coffre n'a
# AUCUN séparateur, sa hauteur constante de 85,8 px fait la grille (§11) ; une
# ligne d'agenda n'a qu'un `border-top` (§12) ; une tuile d'outil est un
# 284×190 à `border: 0`, rayon 0, padding 0, sans ombre (§13) ; et même leur
# écran-guide, l'état vide, ne cumule pas — un filet pointillé de 2 px sur fond
# BLANC (§14). Un huitième relevé est arrivé depuis, au second passage sur les
# to-dos : leur ligne SURVOLÉE prend « un aplat pleine largeur, rien d'autre :
# ni bordure, ni relief, ni décalage » (§15). Il étend la règle du bloc au
# repos vers l'ÉTAT — et c'est la raison de fond pour laquelle `hover:shadow`
# n'est pas compté ici comme une ombre : le survol a son propre trait unique,
# les mélanger empêcherait de mesurer l'un comme l'autre.
#
# La règle qui en sort : **un bloc de contenu dans le flux porte UN trait de
# chrome au plus** — un filet, OU une hauteur constante, OU un fond léger.
# Jamais l'empilement fond + bordure + ombre. Les objets FLOTTANTS (menus,
# popovers, modales, trays) y échappent : détachés de la page, ils ont besoin
# du cumul pour s'en détacher.
#
# Ce test ne recompose rien. Il compte, et il empêche le motif de repousser.
class TraitUniqueLintTest < ActiveSupport::TestCase
  # Base relevée le 2026-08-03 sur `main`, avec les définitions ci-dessous :
  # **164 chaînes de classes cumulantes dans 82 fichiers de vues**.
  #
  # CE NOMBRE EST FAIT POUR DESCENDRE, et il a déjà descendu une fois sous ce
  # cliquet — c'est la meilleure preuve que le mécanisme tient. L'audit relevait
  # **165** au moment où il a été écrit ; quand #586 (= issue #581) a été mergée
  # dans `main`, le test a rougi sur la SECONDE assertion en disant exactement :
  #
  #     Le compte est descendu à 164 : mets `INVENTAIRE` à jour d'autant.
  #     Ce qui a descendu : app/views/projects/_tool_tile.html.erb (2 → 1)
  #
  # **Ce n'est pas une panne, c'est le mécanisme** : on met la ligne nommée à
  # jour et on repart. Un plafond qui ne suit pas la descente est un cliquet qui
  # a lâché — il laisserait silencieusement la place de réintroduire ce qu'on
  # vient de retirer.
  #
  # Combien les issues dédiées font-elles descendre ? **1 en tout.** J'avais
  # d'abord écrit 7, en attribuant les occurrences par CHEMIN DE FICHIER — tout
  # `schedules/` et `calendar/` à #580, tout `projects/` à #581. Un chemin n'est
  # pas un périmètre, et la mesure l'a dit sans ménagement, en comptant cette
  # définition-ci sur les arbres réels, puis vérifié après merge :
  #
  #   #580 (calendrier, mergée)      → 0 retirée   — prédit 2 : FAUX
  #   #581 (tuile du dock, mergée)   → 1 retirée   — prédit 1 : juste
  #   #582 (états vides, mergée)     → 0 retirée   — prédit 0 : juste
  #   #577 (lentilles) · #576 (chat) → 0 retirée   — mesuré avant merge
  #
  # #580 rend l'agenda par défaut et le remet en texte ; la **grille de mois
  # subsiste derrière le sélecteur de vue** (§12), et son cadre n'était pas
  # dans son périmètre. De même, une carte de projet, la pastille « + » posée
  # sur une tuile et l'aide de saut ne sont pas des tuiles d'outil : #581 ne
  # les touche pas. Le seul cran réel aura été le local `card` de
  # `projects/_tool_tile.html.erb`, remplacé par `group block h-[190px]
  # overflow-hidden`.
  #
  # La leçon vaut plus que le nombre : **le motif ne recule pas parce qu'un
  # écran est repris, il recule quand c'est CE BLOC-LÀ qui est repris.** Le
  # gros du motif (135 sur 164, soit 82 %) vit dans les LENTILLES, où aucun
  # relevé Basecamp n'existe encore — donc plateau après ce cran, et la suite
  # demande de mesurer avant de recomposer.
  #
  # La base est tenue FICHIER PAR FICHIER, et pas comme un seul entier, pour une
  # raison éprouvée sur l'anti-probe : un total nu ne sait pas dire QUI a bougé.
  # Il nommait « les plus chargés » — et le bloc que je venais d'ajouter à
  # `schedules/show.html.erb` n'était pas dans ce palmarès, donc le message
  # pointait cinq fichiers innocents. L'inventaire permet de nommer exactement
  # ce qui monte et ce qui descend. Il attrape en prime une compensation — un
  # cadre retiré ici, un autre posé là — qu'un total masquerait parfaitement.
  # C'est aussi le recensement de `VISUAL-PARITY.md` sous forme exécutable : les
  # deux ne peuvent plus diverger en silence.
  # #749 — `mileage_claims/new.html.erb` (1 cadre) a QUITTÉ l'inventaire avec la
  # vue elle-même : on ne soumet plus de note à la main, les kilomètres se
  # saisissent sur le timesheet. Le compte descend de 163 à 162 — un plafond qui
  # ne descend pas est un cliquet qui a lâché.
  INVENTAIRE = {
    # Refonte, étape 6 (2026-10-16) — l'écran Activités devient le catalogue ;
    # son état vide perd l'ombre, et le fichier QUITTE l'inventaire : 1 → 0.
    # #1013 — la fiche Academio (5 cumuls) s'est scindée en deux écrans Projecto :
    # la page de l'outil « Formation » (inscriptions + packs) et ses réglages
    # (type & lieu + détails). Le compte descend de 5 à 4 au passage.
    "app/views/trainings/edit.html.erb"                             => 3,
    "app/views/shared/_jump_menu.html.erb"                          => 1,
    "app/views/participant_lists/attendances/show.html.erb"          => 1,
    "app/views/academio/finances/show.html.erb"                     => 6,
    "app/views/academio/ideas/index.html.erb"                       => 2,
    "app/views/academio/locations/index.html.erb"                   => 3,
    "app/views/academio/reporting/show.html.erb"                    => 2,
    "app/views/participant_lists/session_feedbacks/index.html.erb"   => 2,
    "app/views/academio/types/index.html.erb"                       => 2,
    "app/views/administratio/caisse/show.html.erb"                  => 2,
    "app/views/administratio/expenses/edit.html.erb"                => 2,
    "app/views/administratio/expenses/new.html.erb"                 => 1,
    "app/views/administratio/expenses/show.html.erb"                => 1,
    "app/views/administratio/general_assemblies/edit.html.erb"      => 2,
    "app/views/administratio/general_assemblies/index.html.erb"     => 2,
    "app/views/administratio/general_assemblies/new.html.erb"       => 1,
    "app/views/administratio/members/from_contacts.html.erb"        => 2,
    "app/views/administratio/members/index.html.erb"                => 1,
    "app/views/administratio/members/new.html.erb"                  => 1,
    "app/views/administratio/membership_fee_rates/index.html.erb"   => 2,
    "app/views/administratio/membership_fee_rates/new.html.erb"     => 1,
    "app/views/administratio/mileage_claims/index.html.erb"         => 1,
    "app/views/administratio/mileage_claims/pay.html.erb"           => 1,
    "app/views/administratio/mileage_claims/show.html.erb"          => 1,
    "app/views/administratio/products/edit.html.erb"                => 1,
    "app/views/administratio/products/index.html.erb"               => 1,
    "app/views/administratio/products/new.html.erb"                 => 1,
    "app/views/administratio/revenues/edit.html.erb"                => 2,
    "app/views/administratio/revenues/new.html.erb"                 => 1,
    "app/views/administratio/revenues/show.html.erb"                => 1,
    "app/views/administratio/sales/index.html.erb"                  => 1,
    "app/views/administratio/sales/new.html.erb"                    => 2,
    "app/views/administratio/structures/index.html.erb"             => 2,
    "app/views/administratio/transactions/_movements.html.erb"      => 1,
    "app/views/administratio/transactions/edit.html.erb"            => 1,
    "app/views/administratio/transactions/new.html.erb"             => 1,
    "app/views/administratio/transactions/reconcile_panel.html.erb" => 1,
    "app/views/administratio/tva/_grilles.html.erb"                 => 4,
    "app/views/administratio/tva/_synthese.html.erb"                => 4,
    "app/views/campfires/files.html.erb"                            => 1,
    "app/views/card_columns/show.html.erb"                          => 2,
    "app/views/cards/show.html.erb"                                 => 1,
    "app/views/chatbots/index.html.erb"                             => 2,
    "app/views/cloud_links/show.html.erb"                           => 1,
    "app/views/contacts/_detail.html.erb"                           => 1,
    "app/views/contacts/_list.html.erb"                             => 2,
    "app/views/message_categories/index.html.erb"                   => 1,
    "app/views/messages/show.html.erb"                              => 1,
    "app/views/nurserio/lots/edit.html.erb"                         => 1,
    "app/views/nurserio/lots/index.html.erb"                        => 2,
    "app/views/nurserio/lots/new.html.erb"                          => 1,
    "app/views/nurserio/orders/index.html.erb"                      => 2,
    "app/views/nurserio/orders/show.html.erb"                       => 5,
    "app/views/nurserio/pickups/index.html.erb"                     => 3,
    "app/views/nurserio/preparation/show.html.erb"                  => 2,
    "app/views/planto/grid/_input.html.erb"                         => 1,
    "app/views/planto/grid/_shell.html.erb"                         => 3,
    "app/views/projects/_grid.html.erb"                             => 1,
    "app/views/projects/_project_card.html.erb"                     => 1,
    "app/views/public/inscriptions/show.html.erb"                   => 6,
    "app/views/public/payments/show.html.erb"                       => 1,
    # #1206 — LE SEUL CRAN QUI MONTE, ET IL EST ASSUMÉ (159 → 160).
    #
    # La règle du trait unique parle des blocs de CONTENU dans le flux d'un
    # écran de travail. La carte d'authentification n'en est pas un : elle EST
    # l'écran, seule sur une page vide, et son cadre est ce qui la fait tenir —
    # c'est la même exception que `sessions/new` s'accorde depuis toujours, une
    # ligne plus bas et pour la même raison.
    #
    # Michael a tranché (#1206) que les trois écrans de mot de passe portent
    # cette carte : sans elle, le premier écran que voit un nouveau membre reste
    # un échafaudage Rails nu, et l'écran suivant est fini. Le cumul est donc
    # voulu, et le cliquet doit l'enregistrer plutôt que l'interdire.
    #
    # UN, pour TROIS écrans : la coquille est écrite une seule fois dans ce
    # partiel. Recopiée dans chaque vue, elle aurait coûté trois crans — c'est
    # la raison la plus concrète d'avoir factorisé.
    "app/views/passwords/_screen.html.erb"                          => 1,
    "app/views/sessions/new.html.erb"                               => 1,
    "app/views/todosets/_cards.html.erb"                            => 1,
    # T-j (2026-08-05) : le Hill Chart a perdu son cumul (surface sans bordure
    # ni ombre, §19 mesuré) — 2 → 1. Le cliquet descend, le plafond suit.
    # #1035 (2026-09-03, ISC-897) : le dernier cumul de l'écran To-dos part avec
    # le cadre du formulaire de nouvelle liste — un panneau blanc bordé ET ombré
    # posé sur la page, là où leur formulaire se tient par son seul espacement.
    # `todosets/show.html.erb` QUITTE donc l'inventaire : 1 → 0.
    "app/views/uploads/show.html.erb"                               => 2,
    # 2026-10-08 — l'écran du coffre a quitté `show` pour un partiel partagé
    # avec la lentille Academy : le même cran, déménagé.
    "app/views/vaults/_screen.html.erb"                             => 1
  }.freeze

  # Le plafond DÉRIVE de l'inventaire : un seul nombre à tenir, jamais deux qui
  # se contredisent. 164 au 2026-08-03.
  PLAFOND_CUMULS = INVENTAIRE.values.sum

  # --- Les trois traits, mesurés sur le jeton nu -----------------------------
  #
  # Une ombre. `shadow-none` ne compte pas : il ANNULE. Aucun `drop-shadow-*`
  # ni `inset-shadow-*` dans le corpus au moment du relevé — la famille
  # `shadow` y est donc exclusivement du `box-shadow`.
  OMBRE = /\Ashadow(?:-(?!none\z).+)?\z/

  # Une bordure PÉRIPHÉRIQUE — celle qui fait un cadre. Le mot-classe `border`
  # nu, ou une largeur explicite. Sont exclus, et c'est le cœur de la
  # définition : les FILETS (`border-t`, `border-b`, `border-x`…), qui sont
  # précisément le trait unique que Basecamp s'autorise (§10, §12) ; `border-0`,
  # qui retire ; et `border-<couleur>` sans largeur, qui ne peint rien tant
  # qu'une largeur n'est pas posée ailleurs.
  BORDURE = /\Aborder(?:-[24])?\z/

  # Un fond. `bg-transparent` et `bg-none` ne posent rien.
  FOND = /\Abg-(?!transparent\z|none\z).+\z/

  # L'exception nommée par la règle : un objet DÉTACHÉ de la page a besoin du
  # cumul pour s'en détacher. Menus, popovers, pickers, trays, modales — les 21
  # occurrences que ce garde-fou écarte ont été relues une à une le 2026-08-03 :
  # 20 dropdowns/popovers et un aperçu `lg:sticky`. Aucune n'est un bloc de
  # contenu dans le flux. (La 20e est arrivée en cours de nuit avec #583 :
  # `todosets/_todo_line_menu.html.erb`, le menu de ligne de tâche — un
  # dropdown, donc écarté à juste titre, et la preuve que le garde-fou fait son
  # travail sur du code qui n'existait pas quand la règle a été écrite.)
  FLOTTANT = /\A(?:absolute|fixed|sticky)\z/

  # --- Ce qu'est « un attribut class », concrètement -------------------------
  #
  # Toute chaîne littérale d'une vue, et pas seulement un `class=` ou un
  # `class:` syntaxique. La raison est mesurée, pas théorique : la tuile d'outil
  # que l'issue nomme (`projects/_tool_tile.html.erb`) écrit son cadre dans un
  # LOCAL Ruby — `card = "… border … bg-white … shadow-xs"` — repassé plus bas
  # en `class: card`. Un extracteur strictement syntaxique manquait donc
  # l'occurrence même que l'issue citait en exemple. 78 options `class:` du
  # corpus prennent ainsi une valeur non littérale (`card`, `base`,
  # `overflow_menu_item_class`…). Élargir aux chaînes littérales rattrape ces
  # cas et n'ajoute, mesuré le 2026-08-03, que **2 occurrences** — toutes deux
  # de vraies listes de classes. Une chaîne portant à la fois `border`, `bg-*`
  # et `shadow*` dans une vue EST une liste de classes ; il n'existe pas de
  # prose qui ressemble à ça.
  #
  # Les balises ERB internes sont avalées d'un bloc (`<%.*?%>`) : sans ça, un
  # `<%= a ? "x" : "y" %>` au milieu d'un attribut couperait la chaîne à son
  # premier guillemet interne et on perdrait la fin de la liste.
  CHAINE = /"((?:<%.*?%>|[^"])*)"/m

  # Les COMMENTAIRES ERB sont neutralisés avant de compter. Ce qui compte, ce
  # sont les classes qui ARRIVENT AU NAVIGATEUR : un cadre décrit en prose n'en
  # dessine aucun. La leçon vient du cliquet voisin, qui a compté « #578 » —
  # une référence d'issue — comme une couleur hexadécimale de trois chiffres.
  # Ici le retrait n'écarte aucune occurrence AUJOURD'HUI (mesuré : 164 avec
  # comme sans) ; le troisième test ci-dessous prouve donc le mécanisme sur une
  # source fabriquée, plutôt que de le supposer.
  #
  # Le remplacement conserve les SAUTS DE LIGNE du commentaire : les numéros de
  # ligne du recensement restent ceux du fichier réel.
  COMMENTAIRE_ERB = /<%#.*?%>/m

  # Les mailers sont hors périmètre : un client mail ne connaît ni les
  # variables CSS ni les classes utilitaires — tout y est en dur par nécessité.
  def self.vues
    Dir[Rails.root.join("app/views/**/*.erb")].reject { |f| f.include?("_mailer/") }.sort
  end

  def rendu(chemin) = File.read(chemin).gsub(COMMENTAIRE_ERB) { |c| "\n" * c.count("\n") }

  # Une chaîne cumule-t-elle les trois traits ?
  #
  # Asymétrie assumée entre les deux lectures des variantes (`hover:`, `lg:`…) :
  # — pour les TROIS TRAITS, seul le jeton NU compte. `hover:shadow` sur une
  #   carte plate au repos est un soulèvement, pas une ombre ; le registre les
  #   nomme d'ailleurs séparément (« rayon + bordure + ombre + soulèvement »).
  #   Compter le survol gonflerait la base de 21 cartes qui, à l'arrêt, ne
  #   portent que le double fond + bordure — mesuré le 2026-08-03 : 185 au lieu
  #   de 164. Ce sont surtout les cartes d'Adminland et de Hub settings.
  # — pour l'EXCLUSION des flottants, la variante est ignorée. Un `lg:sticky`
  #   est un objet détaché dès le laptop ; le manquer produirait un faux
  #   positif, ce que ce cliquet ne doit jamais faire.
  def cumul?(valeur)
    jetons = valeur.gsub(/<%.*?%>/m, " ").split(/\s+/).reject(&:empty?)
    return false if jetons.any? { |j| j.split(":").last =~ FLOTTANT }

    nus = jetons.reject { |j| j.include?(":") }
    nus.any? { |j| j =~ OMBRE } && nus.any? { |j| j =~ BORDURE } && nus.any? { |j| j =~ FOND }
  end

  def cumuls(source) = source.scan(CHAINE).flatten.count { |v| cumul?(v) }

  test "la définition du cumul dit oui ou non sur les cas connus" do
    # Chaque cas vient d'une vue réelle, relevée le 2026-08-03. Ce test protège
    # la DÉFINITION : si quelqu'un « répare » une des regex ci-dessus pour faire
    # passer un compte, c'est ici que ça casse, pas dans la baseline.
    cas = {
      # Le Hill Chart (`todosets/show.html.erb` l. 53) — le cumul complet.
      "mt-6 rounded-2xl border border-loam-200/70 bg-white p-5 shadow-xs" => true,
      # `border-2` compte aussi : une largeur explicite fait un cadre.
      "rounded-lg border-2 border-dashed border-humus-300 bg-white p-4 shadow-sm" => true,
      # La rangée « Prochains événements » (`schedules/show.html.erb` l. 194) :
      # fond + bordure + rayon, SANS ombre. Un double — que l'audit liste et
      # que le cliquet, qui ne mesure que le pire cran, ne compte pas.
      "group flex rounded-xl border border-loam-200/70 bg-white p-4" => false,
      # Une carte plate au repos qui se soulève au survol (`adminland/…`).
      "rounded-xl border border-loam-200 bg-white p-5 hover:shadow" => false,
      # Un menu flottant — l'exception nommée par la règle.
      "absolute right-0 z-20 rounded-xl border border-loam-200 bg-white p-2 shadow-lg" => false,
      # Un aperçu collant : détaché dès le laptop, la variante ne le sauve pas.
      "lg:sticky lg:top-6 rounded-2xl border border-loam-200/70 bg-white shadow-xs" => false,
      # Un FILET : le trait unique que Basecamp s'autorise (§10, §12).
      "border-t border-loam-200 bg-white p-4 shadow-xs" => false,
      # `border-<couleur>` sans largeur ne peint aucun cadre.
      "rounded-xl border-loam-200 bg-loam-100 p-4 shadow-xs" => false,
      # `border-0` retire la bordure au lieu d'en poser une.
      "border-0 bg-white p-4 shadow-xs" => false,
      # Une ombre annulée n'est pas une ombre.
      "rounded-xl border border-loam-200 bg-white p-4 shadow-none" => false,
      # Pas de fond : deux traits, pas trois.
      "rounded-xl border border-loam-200 bg-transparent p-4 shadow-xs" => false
    }

    cas.each do |classes, attendu|
      assert_equal attendu, cumul?(classes), <<~MSG
        La définition s'est déplacée sur un cas connu.
        Chaîne : #{classes}
        Attendu : #{attendu ? 'un cumul' : 'PAS un cumul'} — obtenu l'inverse.
      MSG
    end
  end

  test "un cumul écrit dans un commentaire ERB ne compte pas" do
    # Le garde-fou n'écarte rien dans le corpus d'aujourd'hui (164 avec comme
    # sans commentaires) : je le prouve donc sur une source fabriquée, sinon je
    # ne saurais jamais s'il fonctionne. Un cadre cité en exemple dans une note
    # de code n'arrive à aucun navigateur.
    source = <<~ERB
      <%# Avant #584, ce bloc portait "rounded-2xl border border-loam-200 bg-white shadow-xs"
          et c'est exactement ce qu'on ne veut plus. %>
      <div class="rounded-2xl border-t border-loam-200 bg-white">ok</div>
    ERB

    assert_equal 1, cumuls(source), "sans neutralisation, le commentaire compte"
    assert_equal 0, cumuls(source.gsub(COMMENTAIRE_ERB) { |c| "\n" * c.count("\n") }),
      "le cumul cité en commentaire est encore compté : la neutralisation ERB a lâché"
  end

  test "aucun bloc de contenu ne cumule fond + bordure + ombre de plus qu'hier" do
    par_fichier = self.class.vues.filter_map do |f|
      n = cumuls(rendu(f))
      [ f.sub("#{Rails.root}/", ""), n ] if n > 0
    end.to_h
    total = par_fichier.values.sum

    ecart = ->(sens) {
      (par_fichier.keys | INVENTAIRE.keys).filter_map do |f|
        avant, apres = INVENTAIRE.fetch(f, 0), par_fichier.fetch(f, 0)
        "#{f} (#{avant} → #{apres})" if sens == :monte ? apres > avant : apres < avant
      end
    }

    assert_operator total, :<=, PLAFOND_CUMULS, <<~MSG
      #{total} blocs cumulent fond + bordure + ombre contre #{PLAFOND_CUMULS} au plafond,
      dans #{par_fichier.size} fichiers. Le compte ne monte pas.

      Ce qui a monté depuis la base du 2026-08-03 : #{ecart.call(:monte).join(', ')}

      La règle (VISUAL-PARITY.md, « la règle du trait unique ») : un bloc de contenu
      dans le flux porte UN trait de chrome au plus — un filet, OU une hauteur
      constante, OU un fond léger. Basecamp ne cumule nulle part : ni sur une colonne
      de card table (§8), ni sur une liste de to-dos (§9), ni sur une ligne de message
      (§10), de coffre (§11) ou d'agenda (§12), ni sur une tuile d'outil (§13), ni même
      sur son état vide (§14).

      Remède : retirer DEUX des trois traits du bloc ajouté, et garder celui qui porte
      le sens. Si le bloc est un objet FLOTTANT (menu, popover, modale, tray), il a
      droit au cumul — il lui manque alors `absolute`/`fixed`/`sticky`, ce qui est
      probablement un vrai défaut de positionnement.

      Les plus chargés : #{par_fichier.max_by(5, &:last).map { |f, n| "#{f} (#{n})" }.join(', ')}
    MSG

    assert_equal PLAFOND_CUMULS, total, <<~MSG
      Le compte est descendu à #{total} : mets `INVENTAIRE` à jour d'autant.
      Ce qui a descendu : #{ecart.call(:descend).join(', ')}

      Ce n'est pas une panne — c'est le mécanisme du cliquet, et il a déjà servi :
      c'est ainsi que #581 a fait tomber la tuile du dock de 2 à 1 le 2026-08-03.
      Chaque bloc dont on retire un des trois traits fait descendre ce nombre.
      Un plafond qui ne suit pas la descente laisse la place de réintroduire ce
      qu'on vient de retirer.
    MSG
  end
end
