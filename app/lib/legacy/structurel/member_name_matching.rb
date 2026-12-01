module Legacy
  module Structurel
    # Rapprochement DÉTERMINISTE d'un identifiant legacy vers UN Member unique —
    # même algorithme que Conceptio::TimesheetImporter (les timesheets racine et
    # les `actions` portent les mêmes identifiants Notion : « eric-renaux »,
    # « michael », UUID opaques, ou noms complets « Michael Brasseur ») :
    #
    #   1. valeur numérique → LegacyRef("members") (chemin nominal) ;
    #   2. surcharge explicite par id (member_overrides, slug → id legacy members)
    #      → LegacyRef ;
    #   3. surcharge par email (member_email_overrides, slug → email, alimentée par
    #      le MEMBER-MAP validé — MemberMap) → Member trouvé par email : arbitre
    #      les ambiguïtés (« michael » Brasseur vs Collignon) que le rapprochement par
    #      nom refuse de deviner ;
    #   4. slug → rapprochement par nom sur les Member : slug complet du nom
    #      (ordre des mots libre) ou PRÉFIXE UNIQUE (« anne-g » → « Anne
    #      Lemercier ») ; ambigu (« michael » → Brasseur ET Collignon) ou introuvable
    #      → nil (jamais de tie-break deviné), arbitrage via la surcharge.
    #
    # LOOKUP PUR : ne logge jamais — l'appelant décide (unresolved! une seule
    # fois par ligne, jamais de double comptage).
    module MemberNameMatching
      private

      # Identifiant legacy (numérique / slug / UUID / nom complet) → Member ou nil.
      def member_from_identifier(raw)
        raw = raw.to_s.strip
        return nil if raw.blank?
        return LegacyRef.for("members", raw)&.new_record if raw.match?(/\A\d+\z/)

        slug = member_overrides.key?(raw) ? raw : raw.parameterize
        if member_overrides.key?(slug)
          return LegacyRef.for("members", member_overrides.fetch(slug))&.new_record
        end

        if (email = member_email_overrides[raw] || member_email_overrides[slug]).present?
          return Member.find_by(email: email)
        end

        match_member_by_slug(slug)
      end

      def member_overrides = @member_overrides ||= {}
      def member_email_overrides = @member_email_overrides ||= {}

      # UN SEUL Member candidat sinon rien — mémoïsé par slug.
      def match_member_by_slug(slug)
        return nil if slug.blank?
        @member_slug_cache ||= {}
        @member_slug_cache.fetch(slug) do
          tokens = slug.split("-").sort
          matches = Member.all.select do |m|
            full = m.name.to_s.parameterize
            full == slug || full.split("-").sort == tokens || full.start_with?(slug)
          end
          @member_slug_cache[slug] = (matches.size == 1 ? matches.first : nil)
        end
      end
    end
  end
end
