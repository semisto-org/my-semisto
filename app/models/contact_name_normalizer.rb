require "set"

# #1176 (ISC-1099 → ISC-1101) — LES RÈGLES DU NOM D'UNE PERSONNE, SANS BASE.
#
# Le CRM du hub est né de sources hétérogènes (import legacy, inscriptions
# publiques, saisies à la main, formulaires Tally) et deux désordres distincts y
# cohabitent : des fiches dont le prénom et le nom sont INVERSÉS (« GIRARDIN
# Adrien »), et une casse INCOHÉRENTE (« PEETERS », « Peeters », « peeters »
# pour la même personne).
#
# Cet objet porte les règles — et rien d'autre. Il ne connaît ni la base, ni le
# modèle `Contact`, ni la tâche rake : on lui donne deux chaînes et un lexique,
# il rend un verdict. C'est ce qui rend le cœur du risque testable au cas par
# cas, parce que le cœur du risque est là : **un faux positif renomme une vraie
# personne**, et personne ne s'en aperçoit avant l'e-mail de trop.
#
# Trois propriétés que le code porte, plutôt que de les promettre :
#
# 1. **La casse ne se force JAMAIS à la saisie** (ISC-1099). `nettoyer` enlève
#    les espaces de trop et rien de plus : « van den Berg », « d'Hondt » et
#    « McCarthy » sont justes, et une règle mécanique appliquée à l'écriture les
#    casserait. Le recasage (`civil_case`) est un geste SÉPARÉ, réservé à la
#    passe de réparation, et il ne touche que ce qui est manifestement cassé.
#
# 2. **Les capitales sont un RENDU, pas une donnée** (arbitrage Michael du
#    2026-09-09). La base garde la casse civile — `Girardin`, `van den Berg`,
#    `Di Rupo` — et c'est `Contact#display_name` qui met le nom de famille en
#    capitales à l'écran. Stocker « VAN DEN BERG » détruirait l'information :
#    aucune passe ultérieure ne saurait retrouver si la particule était « van »
#    ou « Van ».
#
# 3. **Une seule règle s'applique, la PREMIÈRE qui conclut** (ISC-1100), et
#    l'abstention est un résultat comme un autre : une fiche dont aucune règle
#    ne conclut n'est PAS touchée, elle est reportée comme « ambiguë » et se
#    corrige à la main dans Contacto.
class ContactNameNormalizer
  # Le verdict rendu pour une fiche. `rule` nomme ce qui a conclu (c'est ce que
  # le rapport imprime, sinon on relit un changement sans savoir pourquoi il a eu
  # lieu) ; `ambiguous` est vrai quand AUCUNE règle n'a conclu sur l'ordre.
  Verdict = Struct.new(:first_name, :name, :rule, :inversion, :ambiguous, keyword_init: true) do
    def ambiguous? = !!ambiguous
    def inversion? = !!inversion
  end

  # Les espaces qui ne se voient pas mais qui cassent tout : insécable, insécable
  # étroit, espace-chiffre, fine, très fine. Un « Jean Dupont » collé depuis
  # un PDF ne se trouve pas à la recherche et ne se trie pas avec les autres.
  NON_BREAKING_SPACES = "     ".freeze

  # Les séparateurs INTERNES d'un composant de nom : le trait d'union et
  # l'apostrophe (droite et typographique). Chacun redémarre une capitale —
  # « JEAN-PIERRE » → « Jean-Pierre », « D'HONDT » → « D'Hondt ».
  SEPARATORS = /([-–'’])/

  # Les particules qui restent en MINUSCULES dans un nom de famille : « van den
  # Berg », « de Villers », « di Rupo ».
  #
  # `le`, `la` et `les` en sont volontairement ABSENTS : l'usage français les
  # capitalise (« Le Roy », « La Fontaine »), et une particule de trop abîme des
  # noms justes — exactement ce qu'on cherche à éviter. La zone grise assumée est
  # flamande : « DE SMET » et « VAN DAMME » se recasent ici en « de Smet » et
  # « van Damme » alors que l'usage belge les capitalise. Le rapport les montre
  # ligne à ligne avant d'écrire, et une fiche déjà en casse mixte (« De Smet »)
  # n'est jamais touchée.
  PARTICLES = %w[van von de den der des du da das di della dos ten ter of zu].to_set.freeze

  # Prénoms FR / NL / EN courants — le socle embarqué de la règle 2, complété au
  # moment de la passe par les prénoms non ambigus du CRM lui-même. La liste n'a
  # pas à être exhaustive : elle n'ARBITRE pas, elle permet seulement à la règle
  # de conclure ; ce qu'elle ignore ressort en « ambigu » et se corrige à la main.
  CURRENT_FIRST_NAMES = %w[
    adrien agnes alain albert alex alexandra alexandre alice aline alison amandine amelie
    anaelle anais andre andrea andreas anne anne-marie anne-sophie annick annie antoine anton
    arnaud arthur astrid aude audrey augustin aurelie aurelien axel barbara bart bastien beatrice
    benjamin benoit bernadette bernard bert bertrand bruno camille carine carl carla carlo carole
    caroline catherine cecile cedric celine chantal charles charles-antoine charline charlotte
    chloe christel christelle christian christiane christina christine christophe claire clara
    claude claudia clement colette corentin corinne cyril cynthia damien daniel daniele danielle
    daphne david debora deborah delphine denis denise diane didier dieter diego dimitri dirk
    dominique dorothee edgar edith eduard edouard eleonore elena eliane elias elisa elisabeth
    elise ellen elodie eloise emeline emilie emilien emma emmanuel emmanuelle eric erik esther
    etienne eva evelyne fabian fabien fabienne fabrice fanny felix ferdinand fernand filip
    florence florent florian francis francois francoise frank frederic frederik gabriel gabrielle
    gaelle gaetan geoffrey georges gerald gerard germain ghislaine gilbert gilles gisele grace
    gregoire gregory guillaume guy gwenaelle hanne hans harry heidi helena helene henri henry
    herman hilde hubert hugo hugues ian ida ines ingrid irene isabelle ivan jacqueline jacques
    james jan jana jane jean jean-baptiste jean-claude jean-francois jean-luc jean-marc jean-marie
    jean-michel jean-paul jean-philippe jean-pierre jeanne jeff jennifer jenny jeremie jeremy
    jerome jessica joachim joel johan johanna john jonas jonathan jordan jorge josee joseph
    josephine josiane judith jules julie julien juliette justine karel karen karin karine katrien
    kevin kim koen laetitia laura laure laurence laurent lea leo leon leonard leopold lieve lieven
    lila lisa lise loic lore lotte louis louise luc luca lucas lucie lucienne ludivine ludovic
    luk lydia lydie maarten madeleine magali maite manon marc marcel marco margaux marguerite maria
    marianne marie marie-christine marie-claire marie-france marie-laure marie-noelle marielle martin
    marijke marina marine mario marion marjorie mark marlene martha martine mathias mathieu
    mathilde matthias matthieu maud maurice maxime melanie melissa michael michel michele micheline
    michelle mieke mike mireille miriam mohamed mohammad monique morgane muriel myriam nadia nadine
    naomi natacha natalie nathalie nathan nelly nicolas nicole niels nina noemie nora norbert
    octave odile olivia olivier oscar pascal pascale patricia patrick paul paula pauline pedro
    peter philippe pierre pierre-yves pieter quentin rachel rafael raphael raymond rebecca regine
    remi rene renaud ria richard rita robert roger roland romain romy ronald rosa rose ruben rudi
    rudy ruth sabine sabrina salomon samuel sandra sandrine sara sarah sebastien serge severine
    sigrid simon simone sofia sofie solange sonia sophie stefaan stefan stephane stephanie steven
    suzanne sven sylvain sylvie tanguy tania tatiana thibaut thierry thomas tim timothee tina
    tom tony valentin valentine valerie vanessa veerle vera veronique victor victoria vincent
    virginie vital vivian wendy werner wim wilfried willem william wouter xavier yannick yves
    yvette yvon yvonne zoe
  ].to_set.freeze

  # #1176 (ISC-1100, abstention) — LES MOTS QUI SONT PRÉNOM **ET** PATRONYME.
  #
  # « Martin », « Simon », « Laurent » : l'issue les nomme, et pour cause — c'est
  # exactement là que la règle 2 renommerait une vraie personne. Le CRM sait déjà
  # repérer ceux qui figurent des deux côtés de SES fiches ; ce socle-ci couvre
  # le cas où il n'y en a qu'un seul en base, où rien ne trahirait le piège.
  #
  # Ils ne sont pas exclus de TOUTE règle : la règle 1 continue de conclure sur
  # eux quand la casse tranche (« MARTIN / Dupont » reste un nom de famille crié).
  # Seule la règle 2 — celle qui devine — s'abstient.
  SURNAMES_ALSO_FIRST_NAMES = %w[
    adam albert alexandre andre antoine arthur aubert augustin benoit bernard blaise charles
    claude clement colin denis didier etienne fabre felix ferdinand florent francois gabriel
    georges gerard gilbert gilles gregoire guillaume henri hubert hugo jacques jean joseph
    jules julien lambert laurent leon leonard louis luc lucas marc marcel martial martin
    mathieu maurice michel nicolas noel norbert octave olivier pascal patrick paul philippe
    pierre raymond remi remy richard robert roger roland samuel simon thomas valentin victor
    vincent vital xavier
  ].to_set.freeze

  # ── Nettoyage (ISC-1099) ──────────────────────────────────────────────────

  # Espaces de tête et de queue supprimés, espaces internes multiples réduits à
  # un, espaces insécables normalisés, chaîne vide ramenée à `nil`.
  #
  # `nil` et jamais `""` : une moitié absente doit être ABSENTE, sinon
  # `display_name` recompose un espace orphelin et la liste affiche un nom qui
  # commence par un blanc.
  def self.clean(value)
    value.to_s.tr(NON_BREAKING_SPACES, " ").squish.presence
  end

  # ── Casse (ISC-1101) ──────────────────────────────────────────────────────

  # La casse civile d'un nom — MAIS seulement s'il est manifestement cassé.
  # « McCarthy » et « van der Meulen » ressortent intacts : on ne corrige que
  # « PEETERS » et « peeters ».
  def self.civil_case(name)
    raw = clean(name)
    return nil if raw.nil?
    return raw unless broken_case?(raw)

    raw.split(" ").map { |word| civil_component(word) }.join(" ")
  end

  # Une casse est « cassée » quand TOUTES les lettres sont capitales, ou toutes
  # minuscules. Une casse mixte est plausible et se laisse tranquille — c'est ce
  # qui protège « McCarthy », « D'Hondt » et « van der Meulen ».
  def self.broken_case?(name)
    letters = name.to_s.scan(/\p{L}/).select { |l| l.upcase != l.downcase }
    return false if letters.size < 2

    letters.all? { |l| uppercase?(l) } || letters.none? { |l| uppercase?(l) }
  end

  def self.uppercase?(letter) = letter == letter.upcase && letter != letter.downcase

  # Un composant en capitales « hors particules » : c'est le signal de la règle 1.
  # « VAN DEN BERG » compte comme capitales (particules retirées, reste « BERG ») ;
  # « Van den Berg » non. Deux lettres au minimum — une initiale isolée (« A. »)
  # ne prouve rien.
  def self.all_in_capitals?(word)
    remainder = clean(word).to_s.split(" ").reject { |m| PARTICLES.include?(m.downcase) }.join
    letters = remainder.scan(/\p{L}/).select { |l| l.upcase != l.downcase }
    letters.size >= 2 && letters.all? { |l| uppercase?(l) }
  end

  # La clé de comparaison d'un mot : sans accent, en minuscules. « Étienne » et
  # « etienne » sont le même prénom, et le CRM contient les deux.
  def self.key(word)
    I18n.transliterate(word.to_s).downcase.strip.presence
  end

  def self.civil_component(word)
    return word.downcase if PARTICLES.include?(word.downcase)

    word.split(SEPARATORS).map { |part| part.match?(/\A[-–'’]\z/) ? part : capitalize_name(part) }.join
  end
  private_class_method :civil_component

  def self.capitalize_name(word)
    return word if word.empty?

    word[0].upcase + word[1..].downcase
  end
  private_class_method :capitalize_name

  # ── L'ordre prénom / nom (ISC-1100) ───────────────────────────────────────

  # `known_first_names` — les mots dont on sait qu'ils sont des prénoms (socle
  # embarqué + prénoms non ambigus du CRM du hub).
  # `ambiguous_words`  — les mots qui figurent des DEUX côtés du CRM (« Martin »,
  #                   « Simon », « Laurent ») : la règle 2 s'abstient sur eux,
  #                   c'est précisément là que naissent les faux positifs.
  def initialize(known_first_names: [], ambiguous_words: [])
    @known_first_names = Set.new(CURRENT_FIRST_NAMES)
    known_first_names.each { |m| (c = self.class.key(m)) && @known_first_names << c }
    @ambiguous_words = Set.new(SURNAMES_ALSO_FIRST_NAMES)
    ambiguous_words.each { |m| (c = self.class.key(m)) && @ambiguous_words << c }
  end

  # Le verdict pour une fiche. Rend TOUJOURS des valeurs nettoyées — même quand
  # aucune règle ne conclut, le nettoyage des espaces, lui, s'applique.
  def verdict(first_name:, last_name:, kind: "person")
    the_first_name = self.class.clean(first_name)
    name    = self.class.clean(last_name)

    rule, inversion = decider(the_first_name, name, kind)
    the_first_name, name = name, the_first_name if inversion

    if kind == "person"
      the_first_name = self.class.civil_case(the_first_name)
      name    = self.class.civil_case(name)
    end

    Verdict.new(first_name: the_first_name, name: name, rule: rule, inversion: inversion, ambiguous: rule == :aucune)
  end

  private

  def decider(first_name, name, kind)
    # Une organisation n'a pas de prénom : le nettoyage s'y applique, jamais
    # l'heuristique (sa raison sociale vit dans `organisation_name`).
    return [ :organisation, false ] unless kind == "person"
    # Il faut DEUX champs pour qu'un ordre existe. Une fiche à moitié vide n'est
    # pas ambiguë, elle est incomplète — et ça ne se répare pas par heuristique.
    return [ :champ_manquant, false ] if first_name.nil? || name.nil?

    first_is_first = known_first_name?(first_name)
    last_is_first    = known_first_name?(name)

    # Règle 1 — un seul des deux champs est en CAPITALES → c'est le nom de famille.
    #
    # UNE réserve, et elle vient du terrain : un champ crié qu'on SAIT être un
    # prénom (« JEAN-PIERRE / Lefèvre ») n'est pas un nom de famille, c'est une
    # saisie en majuscules. Sans cette réserve, la règle 1 inversait une fiche
    # juste — vu au premier rapport de simulation. La casse reste un signal fort,
    # mais elle ne l'emporte pas sur un mot dont on connaît la nature.
    cap_first_name = self.class.all_in_capitals?(first_name) && !first_is_first
    cap_name    = self.class.all_in_capitals?(name) && !last_is_first
    return [ :capitales, true ]  if cap_first_name && !cap_name
    return [ :capitales, false ] if cap_name && !cap_first_name

    # Règle 2 — un seul des deux figure dans les prénoms connus → c'est le prénom.
    return [ :prenom_connu, false ] if first_is_first && !last_is_first
    return [ :prenom_connu, true ]  if last_is_first && !first_is_first

    # Règle 3 — rien ne conclut : on ne touche pas, et on le dit.
    [ :aucune, false ]
  end

  def known_first_name?(word)
    key = self.class.key(word)
    return false if key.nil? || @ambiguous_words.include?(key)

    @known_first_names.include?(key)
  end
end
