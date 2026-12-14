require "test_helper"

# Porte A — le cliquet de l'échelle.
#
# Une échelle typographique et une palette ne tiennent que si l'on ne peut pas
# en sortir sans le dire. Chaque `text-[15px]` posé dans une vue est un cran
# inventé sur place ; chaque `#5b5781` écrit à la main est une couleur qui ne
# suivra pas le token le jour où il bouge. C'est exactement par là que le chat
# avait dérivé : son corps était à `text-[15px]`, hors échelle ET plus petit
# que le leur.
#
# Le cliquet : les compteurs ne peuvent que DESCENDRE. Le test rougit s'ils
# montent — et rougit aussi s'ils descendent sans que le plafond suive, pour
# que le nombre reste vrai plutôt que confortable.
class EchelleVisuelleLintTest < ActiveSupport::TestCase
  # Base relevée le 2026-08-03, avec les définitions ci-dessous.
  #
  # Le compteur de couleurs a fait un aller-retour instructif : ma première
  # définition en donnait 186 contre les 147 notés à l'itération 0, et j'ai
  # écrit que le `grep` d'alors était le fautif. C'était l'inverse. En excluant
  # les commentaires ERB — une référence d'issue comme « #578 » est un hex de
  # trois chiffres parfaitement valide, et le gate la comptait — le compte
  # retombe **exactement sur 147**. La définition d'itération 0 était juste ;
  # c'est la mienne qui était gonflée.
  # 260 → 257 le 2026-08-03 (#580) : la vignette mini-calendrier de l'agenda
  # portait trois `text-[10px]` (mois, jour abrégé, marqueur « aujourd'hui »).
  # Sa disparition les emporte — le plafond descend d'autant.
  # 257 → 256 le 2026-08-04 (P-f) : l'aperçu Card Table perd son `text-[10px]`
  # — leur 10 px mesuré reste SOUS notre plancher de lisibilité, l'aperçu
  # entier passe aux crans (text-xs).
  # 256 → 255 le 2026-08-04 (P-g) : la grosse pastille de date de l'aperçu
  # Calendrier meurt, et son `text-[9px]` avec elle.
  # 255 → 254 le 2026-08-04 (P-i) : l'avatar de l'aperçu Chat passe de
  # `text-[11px]` au cran `text-xs` du registre d'avatars.
  # 253 → 252 le 2026-08-17 : le `text-[10px]` de l'encart de réponse rapide est
  # parti avec sa refonte en salon de sidebar (rien d'ajouté — le sélecteur de
  # ping prend le cran `text-xs` du registre d'avatars).
  # 252 → 251 le 2026-08-20 (#743) : le bloc « Membres » du corps de la page
  # projet est retiré comme redondant, et son `text-[10px]` d'avatar avec lui.
  # 249 → 248 le 2026-08-27 (#881) : la frise de l'Activité devient un filet à
  # puces ; le `text-[11px]` de son avatar de carte part avec la carte, et la
  # puce prend le cran nommé `text-micro` du registre.
  # 249 → 246 le 2026-08-27 (#891) : « La totale » rend ses éléments avec les
  # partials de leurs outils, et trois échappements de taille partent avec les
  # présentations parallèles qu'ils portaient — les badges de tâche et la ligne
  # de message prennent les crans nommés du registre.
  # 246 → 245 à la fusion : #881 et #891 ont chacune retiré des échappements de
  # leur côté (une carte de frise, trois présentations parallèles), et les deux
  # baisses s'additionnent. Valeur MESURÉE par le test lui-même, pas déduite —
  # il refuse un plafond trop haut autant qu'un dépassement, ce qui est
  # exactement ce qu'on veut d'un cliquet.
  # 243 → 242 le 2026-09-02 (epic 1014, Phase 1) : l'aperçu de la tuile Plan
  # devient l'aperçu « Conception » — il dit la phase, les espèces, les plants et
  # la dernière transition au lieu du fond de plan, et son `text-[11px]` de
  # pastille de comptage part avec la vignette qu'il légendait.
  # 240 → 236 le 2026-09-03 (#1035, ISC-888/891) : quatre échappements partent
  # avec les blocs qui les portaient. Deux sur l'écran To-dos — l'en-tête du menu
  # « Voir comme… », mis en sommeil, et le `text-[11px]` des libellés de versant,
  # parti avec le hill chart extrait dans `hill_charts/_board` (il y renaît une
  # fois, à l'identique : c'est le même libellé, à un autre fichier). Deux dans
  # `hill_charts/_hill`, dont les deux `text-[10px]` de sous-titres de versant
  # meurent avec le double dessin de la colline — un seul rendu désormais.
  # 236 → 232 le 2026-09-04 (#1031/#1034) : quatre échappements partent avec les
  # blocs qui les portaient. Deux sur l'accueil — le `text-[13.5px]` du titre du
  # bloc « personnes actives » et le `text-[11px]` de son avatar — retirés avec
  # la colonne d'activité (ISC-883) : le bloc renaît en rangée sous l'en-tête,
  # aux crans nommés (`text-sm`, `text-micro`). Un sur la page tâche, le
  # `text-[10px]` d'avatar de ses pastilles de boost écrites en propre, mort
  # avec elles quand l'écran est passé à la barre partagée (ISC-887). Un sur
  # `cloud_links/show`, même mouvement. Valeur MESURÉE par le test lui-même.
  # 201 → 29 le 2026-10-24 (redesign, PR 2) : plus aucun texte sous 13 px. Les
  # `text-[9-12px]` passent à `text-xs`, les initiales d'avatar à `text-glyph`.
  # 26 → 24 : deux échappements partent avec les vues v1 mortes que le nettoyage
  # retire (leurs pages redirigent vers l'app React depuis des mois).
  PLAFOND_TAILLES = 24
  # 147 → 146 le 2026-08-04 : la mort du vocabulaire parallèle des avatars
  # (avatar_color et sa liste AVATAR_BG, dashboard_helper) a retiré un fichier
  # à couleurs hex — le cliquet descend, il ne remontera pas.
  # 146 → 145 le 2026-08-04 (P-f) : l'aperçu Card Table passe au helper
  # `card_column_surface` — son défaut « #9189b8 » écrit dans la vue meurt.
  # 145 → 144 le 2026-08-20 (#749) : la vue de saisie manuelle d'une note de frais
  # kilométriques est retirée — on ne soumet plus de note à la main — et sa
  # couleur en dur part avec elle.
  # 143 depuis #772 : `everything/index.html.erb` a perdu son `#5b5781` en
  # devenant le lanceur — l'accent y passe par le token. Le cliquet descend.
  # 142 depuis #773 : `activity/index.html.erb` a perdu le sien à la passe
  # design — deux vues du même tour, donc deux crans de cliquet.
  # 141 depuis #824 : `folders/show.html.erb` a perdu ses deux `#5b5781` — le
  # repli de couleur d'un dossier vit maintenant dans `folder_color`, écrit une
  # fois et partagé avec l'accueil.
  # 140 → 137 le 2026-09-03 (#1035, ISC-891) : les TROIS vues du hill chart
  # (`todosets/show`, `hill_charts/_hill`, `hill_charts/composer`) peignaient
  # chacune leur courbe avec des `#d6d3d1` / `#e7e5e4` / `#44403c` écrits à la
  # main. La colline n'a plus qu'un rendu, et il prend ses teintes aux tokens
  # (`currentColor` + `text-loam-*`). La couleur d'un POINT reste dynamique —
  # elle vient de `Todolist#hill_color`, pas d'un littéral de vue.
  # 137 → 135 le 2026-09-08 (#1013, ISC-841/842) : les deux écrans per-activité
  # d'Academio (`attendances/show`, `session_feedbacks/index`) sont devenus des
  # sous-pages de l'outil « Formation ». Chacun peignait sa pastille de pôle avec
  # un `style="background: #b01a19"` écrit à la main ; le shell Projecto leur
  # donne l'en-tête commun, et le littéral part avec la vue.
  # 135 → 136 le 2026-09-17 (#1257, ISC-1277) : la My Bar est sortie de
  # `layouts/application` vers `shared/_my_bar`, et le compte est un compte de
  # FICHIERS. Aucune couleur n'a été écrite : ce que le nouveau fichier porte,
  # ce sont deux RÉFÉRENCES D'ISSUE en commentaire RUBY (`# #742`, `# #741`),
  # que le motif lit comme des hex de trois chiffres — le faux positif que
  # `COMMENTAIRE_ERB` neutralise pour les commentaires ERB et qui n'a pas
  # d'équivalent pour les commentaires Ruby d'un `<% %>`. Elles vivaient déjà
  # dans le layout, où le vrai littéral `#5b5781` (theme-color) faisait de toute
  # façon compter le fichier ; la coupure en deux fichiers les fait compter deux
  # fois. Le cliquet garde donc tout son mordant sur les VRAIES couleurs.
  # 132 → 131 le 2026-10-21 : la page TVA prend l'encre de ses intitulés dans
  # `AdministratioTvaHelper#tva_accent` (ses partials sont re-rendus seuls).
  # 131 → 130 le 2026-10-24 : l'écran de fusion de contacts prend ses couleurs des classes.
  # 130 → 129 le 2026-10-24 : les pastilles d'Administratif partent avec
  # l'ancienne interface (`administratio/_nav`).
  # 128 → 127 le 2026-10-28 : la page Activités d'Academy perd sa colonne Carnet
  # et ses accents en dur (réorganisation de la lentille).
  # 127 → 126 le 2026-10-28 : les congés scolaires quittent l'Academy pour les
  # Paramètres du hub (`academio/holidays/index` et son accent en dur s'en vont).
  # 126 → 125 le 2026-11-01 : le grand livre passe au tableau « façon Airtable »
  # (`administratio/transactions/index` perd son accent en dur).
  # 121 → 119 le 2026-11-04 : l'accueil vivant de l'Espace Membre prend ses
  # couleurs de `my_semisto_home.css` (`dashboard/show` et `_wallet` s'en vont).
  # 118 → 102 : seize vues à couleur en dur partent avec les pages v1 mortes (même
  # nettoyage). Le cliquet descend.
  PLAFOND_FICHIERS_HEX  = 102

  # Un cran d'échelle inventé dans la vue : `text-[15px]`, `text-[0.8rem]`.
  ECHAPPEMENT_TAILLE = /text-\[[\d.]+(?:px|rem|em)\]/

  # Une couleur écrite à la main. `(?<![&\w])` écarte les entités HTML
  # (`&#8203;`) et les fragments d'identifiant ; le garde de queue écarte les
  # troncatures d'un hex plus long.
  COULEUR_EN_DUR = /(?<![&\w])#(?:\h{8}|\h{6}|\h{4}|\h{3})(?!\h)/

  # Les COMMENTAIRES ERB sont retirés avant de compter. Une référence d'issue
  # — « #578 » — est un hex de trois chiffres parfaitement valide, et le gate
  # l'a effectivement comptée comme une couleur le 2026-08-03. Ce qui compte
  # ici, ce sont les couleurs qui ARRIVENT AU NAVIGATEUR : une couleur citée en
  # prose n'en peint aucune.
  COMMENTAIRE_ERB = /<%#.*?%>/m

  # Les mailers sont hors périmètre : un client mail ne connaît ni les
  # variables CSS ni les classes utilitaires — tout y est en dur par nécessité.
  # Le corps de la vue, commentaires ERB retirés.
  def rendu(chemin) = File.read(chemin).gsub(COMMENTAIRE_ERB, "")

  def self.vues
    Dir[Rails.root.join("app/views/**/*.erb")].reject { |f| f.include?("_mailer/") }
  end

  test "aucun cran d'échelle n'est inventé dans une vue de plus qu'hier" do
    par_fichier = self.class.vues.filter_map do |f|
      n = rendu(f).scan(ECHAPPEMENT_TAILLE).size
      [ f.sub("#{Rails.root}/", ""), n ] if n > 0
    end
    total = par_fichier.sum(&:last)

    assert_operator total, :<=, PLAFOND_TAILLES, <<~MSG
      #{total} échappements de taille (`text-[Npx]`) contre #{PLAFOND_TAILLES} au plafond.
      Le compte ne monte pas. Remède : poser la valeur dans `@theme`
      (app/assets/tailwind/application.css) et l'appeler par son nom.
      Les plus chargés : #{par_fichier.max_by(5, &:last).map { |f, n| "#{f} (#{n})" }.join(', ')}
    MSG

    assert_equal PLAFOND_TAILLES, total, <<~MSG
      Le compte est descendu à #{total} : descends `PLAFOND_TAILLES` d'autant.
      Un plafond qui ne suit pas est un cliquet qui a lâché.
    MSG
  end

  test "aucune couleur n'est écrite à la main dans une vue de plus qu'hier" do
    fichiers = self.class.vues.select { |f| rendu(f).match?(COULEUR_EN_DUR) }
      .map { |f| f.sub("#{Rails.root}/", "") }.sort

    assert_operator fichiers.size, :<=, PLAFOND_FICHIERS_HEX, <<~MSG
      #{fichiers.size} vues portent une couleur en dur contre #{PLAFOND_FICHIERS_HEX} au plafond.
      Remède : un token dans `@theme`, ou un helper de couleur (`pole_color`, `avatar_color`).
    MSG

    assert_equal PLAFOND_FICHIERS_HEX, fichiers.size, <<~MSG
      Le compte est descendu à #{fichiers.size} : descends `PLAFOND_FICHIERS_HEX` d'autant.
    MSG
  end

  # Redesign 2026-10-24 (PR 2) — le plancher de 13 px. Cliquet à ZÉRO : les crans
  # retirés ne reviennent pas, et `text-glyph` (10 px) ne sert qu'aux initiales et
  # pictogrammes d'une petite boîte carrée (h-N w-N), jamais à du texte qu'on lit.
  SOUS_PLANCHER = /(?<![\w-])(?:text-micro|text-badge|text-meta|text-\[(?:[0-9]|1[0-2])(?:\.\d+)?px\])(?![\w-])/
  GLYPHE_HORS_BOITE = /["'`]([^"'`\n]*(?<![\w-])text-glyph(?![\w-])[^"'`\n]*)["'`]/

  test "aucun texte sous le plancher de 13 px" do
    fautifs = (self.class.vues + Dir[Rails.root.join("app/{helpers,javascript}/**/*.{rb,js}")]).filter_map do |f|
      f.sub("#{Rails.root}/", "") if File.read(f).match?(SOUS_PLANCHER)
    end
    assert_empty fautifs, "Texte sous 13 px (text-micro/badge/meta ou text-[≤12px]) : passe-le à `text-xs`."
  end

  test "text-glyph ne sert qu'aux petites boîtes carrées" do
    fautifs = (self.class.vues + Dir[Rails.root.join("app/{helpers,javascript}/**/*.{rb,js}")]).flat_map do |f|
      File.read(f).scan(GLYPHE_HORS_BOITE).flatten.reject { |cl| cl.match?(/(?<![\w-])h-(?:3\.5|4|5|6|\[\d+px\])(?![\w.-])/) }
              .map { |cl| "#{f.sub("#{Rails.root}/", "")} : #{cl}" }
    end
    assert_empty fautifs, "`text-glyph` hors d'une boîte de 14 à 24 px :\n#{fautifs.join("\n")}"
  end
end
