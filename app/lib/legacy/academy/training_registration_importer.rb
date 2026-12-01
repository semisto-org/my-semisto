module Legacy
  module Academy
    # Phase 6b.4 — `academy/training_registration` → `Participant` (recordable).
    #
    # Une inscription = un Participant rattaché au `participant_list` du projet
    # academy. `Participant` exige un `Contact` (belongs_to obligatoire) : d'où la
    # FUSION PAR EMAIL participant↔contact (ISA 2026-07-02 c), dans cet ordre :
    #   1. Contact CRM déjà importé (LegacyRef sur la self-FK legacy `contact_id`) ;
    #   2. sinon, fusion par email dans le hub — RÉUTILISE un Contact existant sans
    #      l'écraser (la prod vivante fait foi) ;
    #   3. sinon, création d'un Contact personne depuis contact_name/contact_email.
    #
    # Colonnes legacy consommées :
    #   academy_training_registrations.training_id   → projet (via LegacyRef)
    #   academy_training_registrations.contact_id    → Contact (via LegacyRef, étape 1)
    #   academy_training_registrations.contact_email → fusion email (étape 2) / création
    #   academy_training_registrations.contact_name  → first/last name du Contact créé
    # HORS PÉRIMÈTRE (couche Academio / paiements, Phase 6b.2) : payment_status,
    # amount_paid, carpooling, departure_*, stripe_payment_intent_id, photo_consent.
    # La catégorie du participant transite par registration_item/pack (HORS
    # PÉRIMÈTRE) → participant_category laissé nil (optionnel). status → "registered"
    # (défaut sûr ; pas de mapping fiable depuis le legacy), source → "manual".
    class TrainingRegistrationImporter < BaseImporter
      def legacy_table = "academy_training_registrations"
      def target_class = Participant

      private

      def attributes(_row) = { status: "registered" }

      def build_record(_attrs, row)
        project = resolve_project(row, row[:training_id])
        return nil unless project

        contact = resolve_contact(row)
        # Epic #355 P6 — l'import ne touche PAS à l'accès My Semisto : le gate est
        # l'adhésion ASBL, et les membres historiques ont été couverts par le
        # backfill de bascule (P6). Une participation seule n'ouvre plus d'accès
        # (l'ancien invariant P.1 after_create est supprimé — décision epic).
        list = tool_root(project, "participant_list")
        Recording.compose!(
          bucket: project, creator: creator, parent: list,
          recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
          title: contact.display_name
        ).recordable
      end

      # Fusion par email participant↔contact (voir en-tête). Ne réécrit JAMAIS un
      # Contact existant : on réutilise tel quel ; on ne crée qu'en dernier recours.
      def resolve_contact(row)
        if row[:contact_id].present? && (ref = LegacyRef.for("contacts", row[:contact_id]))
          return ref.new_record
        end

        email = row[:contact_email].presence
        if email && (existing = hub.contacts.people.find_by(email: email))
          return existing
        end

        first, last = split_name(row[:contact_name])
        hub.contacts.create!(kind: "person", email: email, first_name: first, last_name: last)
      end

      # `contact_name` (chaîne unique legacy) → first/last. Premier token = prénom,
      # le reste = nom (même règle que ContactImporter).
      def split_name(name)
        parts = name.to_s.strip.split(/\s+/)
        case parts.size
        when 0 then [ nil, nil ]
        when 1 then [ parts.first, nil ]
        else [ parts.first, parts[1..].join(" ") ]
        end
      end
    end
  end
end
