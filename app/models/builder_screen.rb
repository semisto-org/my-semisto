# ISC-1142 (#1182) — CHAQUE ÉCRAN A UN NOM, EN FRANÇAIS.
#
# Une demande capte sa ROUTE (`controller#action`) parce que c'est la seule
# donnée stable : une URL change de forme, un titre de page change de mot, la
# route ne bouge qu'avec le code. Mais `academio/activities#show` ne dit rien à
# la personne qui a signalé le bug, ni au bâtisseur qui trie six mois plus tard.
#
# Ce fichier fait la traduction, et RIEN D'AUTRE : ni table, ni ActiveRecord, ni
# état. Les libellés vivent dans `config/locales/fr.yml` (`builder.screens`),
# comme tout le reste de l'application — un nom d'écran est du texte
# d'interface, pas une constante de code.
#
# L'ACTION SE REPLIE PAR DÉFAUT. Nommer à la main les six actions REST de cent
# quatre-vingts contrôleurs donnerait mille libellés à tenir à jour, dont neuf
# cents diraient « fiche ». On nomme donc le contrôleur, et l'action ajoute son
# suffixe : « Tâches › fiche », « Projets › création ». Une action hors des six
# (un `export`, un `preview`) n'ajoute rien — le nom du contrôleur seul reste
# vrai, là où un suffixe inventé serait faux.
#
# CE QUI ARRIVE À UN CONTRÔLEUR NEUF. À l'exécution : le repli « Terranova »,
# jamais une erreur — on ne perd pas une demande parce qu'un écran vient de
# naître. Au banc : `test/models/builder_screen_test.rb` itère TOUTES les routes
# GET de l'application et exige une entrée pour chacune. L'oubli se voit donc au
# moment où il est gratuit à réparer, pas six mois plus tard sur une fiche.
class BuilderScreen
  # Les actions REST, et elles seules. La clé i18n porte le même nom que
  # l'action ; deux actions peuvent partager un suffixe (`new`/`create`).
  ACTIONS_REPLIABLES = %w[index show new create edit update].freeze

  SEPARATEUR = " › ".freeze

  # `controller#action` → « Academy › Activités › fiche ».
  def self.label(route)
    controleur, action = decouper(route)
    return I18n.t("builder.screen_fallback") if controleur.blank?

    base = libelle_du_controleur(controleur)
    return I18n.t("builder.screen_fallback") if base.blank?

    suffixe = ACTIONS_REPLIABLES.include?(action) ? I18n.t("builder.screen_actions.#{action}", default: nil) : nil
    [ base, suffixe.presence ].compact.join(SEPARATEUR)
  end

  # Le libellé du contrôleur seul, sans l'action — nil s'il n'est pas nommé.
  # C'est CE que le banc exhaustif interroge : il veut savoir si l'entrée
  # existe, pas si le suffixe est joli.
  def self.libelle_du_controleur(controleur)
    # La clé porte le chemin tel quel, slash compris : I18n découpe sur le
    # point, jamais sur le slash, donc `"academio/activities"` est UNE clé.
    I18n.t("builder.screens.#{controleur}", default: nil).presence
  end

  # L'écran d'où part une demande déposée depuis la lentille elle-même — la
  # fiche l'affiche « depuis le Builder » plutôt que de se citer.
  ROUTE_LENTILLE = "builder/requests#new".freeze

  def self.depuis_la_lentille?(route) = decouper(route).first == "builder/requests"

  # `Rails.application.routes.recognize_path` rend un hash ; l'import Tally s'en
  # sert pour retrouver la route d'une URL archivée. Nil si la reconnaissance
  # échoue — une URL de production peut désigner un écran qui n'existe plus.
  def self.route_for_path(path)
    # Un chemin VIDE n'est pas « la racine » : c'est une absence. Sans cette
    # ligne, `recognize_path("")` rend la route racine, et une demande sans page
    # se retrouverait à dire qu'elle vient de l'accueil.
    return nil if path.blank?

    reconnue = Rails.application.routes.recognize_path(path)
    controleur = reconnue[:controller].presence
    return nil if controleur.blank?

    "#{controleur}##{reconnue[:action]}"
  rescue StandardError
    nil
  end

  def self.decouper(route)
    controleur, action = route.to_s.split("#", 2)
    [ controleur.to_s.strip, action.to_s.strip ]
  end
  private_class_method :decouper
end
