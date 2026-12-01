module Legacy
  # Ré-attribue les heures legacy restées au créateur de l'import.
  #
  # Au cutover, une feuille de temps dont le membre ne résolvait pas s'est importée
  # QUAND MÊME (arbitrage Michael 2026-07-07 : ~600 h sinon absentes des totaux),
  # attribuée au créateur de l'import avec l'identifiant legacy tracé en tête de
  # description. En prod, cela fait 402 des 426 lignes du compte de Michael.
  #
  # Les importeurs savent guérir ces lignes au rejeu (`after_import_row`), mais un
  # rejeu exige `LEGACY_DATABASE_URL` — un dump de l'ancienne base, absent du
  # conteneur de prod. Or la guérison n'a besoin d'AUCUNE source externe : le
  # marqueur PORTE l'identifiant. Cette tâche relit donc la donnée elle-même.
  #
  # Elle est idempotente (une ligne guérie n'a plus de marqueur, donc plus de
  # prise) et par défaut elle n'écrit RIEN — `dry_run: false` est un geste
  # explicite, parce qu'elle touche l'identité de six ans d'heures.
  class TimesheetReattribution
    include Legacy::Structurel::MemberNameMatching

    MARKER = /\A\[Membre legacy non rattaché : ([^\]]*)\]\n*/

    Result = Struct.new(:reattribuees, :non_resolues, :examinees, keyword_init: true)

    def initialize(email_overrides: Legacy::Structurel::MemberMap.load, dry_run: true)
      @member_email_overrides = email_overrides.transform_keys(&:to_s)
      @member_overrides = {}
      @dry_run = dry_run
    end

    def run
      reattribuees = Hash.new(0)
      non_resolues = Hash.new(0)
      examinees = 0

      marquees.find_each do |timesheet|
        identifiant = timesheet.description.to_s[MARKER, 1].to_s.strip
        next if identifiant.blank?

        examinees += 1
        user = resolve_user(identifiant)
        if user.nil?
          non_resolues[identifiant] += 1
          next
        end

        heal!(timesheet, user) unless @dry_run
        reattribuees[identifiant] += 1
      end

      Result.new(reattribuees: reattribuees, non_resolues: non_resolues, examinees: examinees)
    end

    private

    # `LIKE` sur le préfixe : le marqueur est TOUJOURS en tête de description
    # (les deux importeurs le composent ainsi), donc l'index n'a rien à inventer.
    #
    # Les lignes NON ACTIVES (corbeille, archive) sont exclues : jetée, une ligne
    # garde son marqueur pour toujours et se compterait éternellement en « non
    # résolue ». Le rapport dirait qu'il reste du travail là où il n'y en a plus —
    # et c'est ce mensonge, pas les lignes, qui coûterait une demi-heure à
    # quelqu'un dans six mois.
    def marquees
      Timesheet.where("description LIKE ?", "[Membre legacy non rattaché :%")
               .joins(:recording).where(recordings: { status: "active" })
               .includes(:recording)
    end

    # L'identifiant tracé prend deux formes selon l'importeur : « Nom / id »
    # (structurel, `fallback_identifier`) ou l'id nu (Conceptio). On essaie donc
    # la chaîne entière PUIS chaque segment — l'id d'abord, il est le plus
    # discriminant — chacun tel quel et paramétré.
    def resolve_user(identifiant)
      candidats(identifiant).each do |candidat|
        member = member_from_identifier(candidat)
        return member.user if member&.user
      end
      nil
    end

    def candidats(identifiant)
      segments = identifiant.split(" / ").map(&:strip).reject(&:blank?).reverse
      ([ identifiant ] + segments).flat_map { |v| [ v, v.parameterize ] }.uniq
    end

    # La guérison, mot pour mot celle des importeurs : ré-attribution, marqueur
    # retiré, titre du recording réparé (il portait l'identifiant legacy).
    def heal!(timesheet, user)
      timesheet.update!(user: user, description: timesheet.description.sub(MARKER, "").presence)
      timesheet.recording&.update!(title: "#{user.full_name} — #{timesheet.hours.to_f} h") # #1063 — registre : nom complet
    end
  end
end
