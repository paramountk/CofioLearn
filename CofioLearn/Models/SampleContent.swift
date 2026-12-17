import Foundation

/// Bundled demo catalogue so the app is fully usable offline and in previews.
/// Replace or supplement with a remote `ContentSource` for production content.
enum SampleContent {
    static let subjects: [Subject] = [
        Subject(
            id: "sci", name: Bilingual("Science Double Award", cy: "Gwyddoniaeth Dwyradd"),
            examBoard: "WJEC", summary: Bilingual("Biology, Chemistry and Physics for the double award.", cy: "Bioleg, Cemeg a Ffiseg ar gyfer y dyfarniad dwbl."),
            colorHex: "#0EA5E9", symbol: "atom", price: 6.99
        ),
        Subject(
            id: "hist", name: Bilingual("History", cy: "Hanes"),
            examBoard: "WJEC", summary: Bilingual("Germany in Transition, 1919–1939.", cy: "Yr Almaen mewn Cyfnod o Newid, 1919–1939."),
            colorHex: "#B45309", symbol: "building.columns.fill", price: 6.99
        ),
        Subject(
            id: "maths", name: Bilingual("Mathematics", cy: "Mathemateg"),
            examBoard: "WJEC", summary: Bilingual("Key algebra techniques for the higher tier.", cy: "Technegau algebra allweddol ar gyfer yr haen uwch."),
            colorHex: "#7C3AED", symbol: "function", price: 6.99
        ),
    ]

    static let folders: [Folder] = [
        Folder(id: "bio", subjectID: "sci", name: Bilingual("Biology", cy: "Bioleg"), order: 0, symbol: "leaf.fill", price: 4.99),
        Folder(id: "chem", subjectID: "sci", name: Bilingual("Chemistry", cy: "Cemeg"), order: 1, symbol: "flask.fill", price: 4.99),
        Folder(id: "phys", subjectID: "sci", name: Bilingual("Physics", cy: "Ffiseg"), order: 2, symbol: "bolt.fill", price: 4.99),
    ]

    static let sets: [FlashcardSet] = [
        FlashcardSet(id: "cells", subjectID: "sci", folderID: "bio", name: Bilingual("Cells & Transport", cy: "Celloedd a Chludiant"),
                     summary: "Cell structure, diffusion, osmosis and active transport.", order: 0),
        FlashcardSet(id: "photo", subjectID: "sci", folderID: "bio", name: Bilingual("Photosynthesis", cy: "Ffotosynthesis"),
                     summary: "How plants make glucose and what limits the rate.", order: 1),
        FlashcardSet(id: "atoms", subjectID: "sci", folderID: "chem", name: Bilingual("Atomic Structure", cy: "Adeiledd Atomig"),
                     summary: "Protons, neutrons, electrons, isotopes and shells.", order: 0),
        FlashcardSet(id: "circuits", subjectID: "sci", folderID: "phys", name: Bilingual("Electric Circuits", cy: "Cylchedau Trydanol"),
                     summary: "Current, potential difference, resistance and power.", order: 0),
        FlashcardSet(id: "weimar", subjectID: "hist", name: Bilingual("The Weimar Republic", cy: "Gweriniaeth Weimar"),
                     summary: "Problems and recovery, 1919–1929.", order: 0),
        FlashcardSet(id: "nazis", subjectID: "hist", name: Bilingual("Rise of the Nazis", cy: "Twf y Natsïaid"),
                     summary: "How Hitler came to power, 1929–1934.", order: 1),
        FlashcardSet(id: "quad", subjectID: "maths", name: Bilingual("Quadratics", cy: "Hafaliadau Cwadratig"),
                     summary: "Factorising, the formula and completing the square.", order: 0),
    ]

    static let miniSets: [MiniSet] = [
        MiniSet(id: "cells-structure", setID: "cells", name: Bilingual("Cell structure", cy: "Adeiledd celloedd"), order: 0),
        MiniSet(id: "cells-transport", setID: "cells", name: Bilingual("Transport", cy: "Cludiant"), order: 1),
    ]

    static let cards: [Flashcard] = {
        var all: [Flashcard] = []

        func add(_ setID: String, _ q: String, _ a: String, qcy: String? = nil, acy: String? = nil,
                 mini: String? = nil, topic: String = "") {
            let order = all.filter { $0.setID == setID }.count
            all.append(Flashcard(
                id: "\(setID)-\(order + 1)", setID: setID, miniSetID: mini, number: order + 1, order: order,
                question: .text(q, cy: qcy), answer: .text(a, cy: acy), subtopic: Bilingual(topic)
            ))
        }

        // Cells & Transport
        add("cells", "What is the function of the nucleus?", "Contains genetic material (DNA) that controls the activities of the cell.", mini: "cells-structure")
        add("cells", "What happens in the mitochondria?", "Aerobic respiration — releasing energy from glucose.", mini: "cells-structure")
        add("cells", "Name three structures found in plant cells but not animal cells.", "Cell wall (cellulose), chloroplasts, and a permanent vacuole.", mini: "cells-structure")
        add("cells", "What is the function of ribosomes?", "Protein synthesis.", mini: "cells-structure")
        add("cells", "What does the cell membrane do?", "Controls what substances enter and leave the cell.", mini: "cells-structure")
        add("cells", "Define diffusion.", "The net movement of particles from a region of higher concentration to a region of lower concentration. It is passive — no energy needed.", mini: "cells-transport")
        add("cells", "Define osmosis.", "The diffusion of water molecules from a dilute solution to a more concentrated solution across a partially permeable membrane.", mini: "cells-transport")
        add("cells", "What is active transport?", "Movement of substances against a concentration gradient (low → high), using energy from respiration and carrier proteins.", mini: "cells-transport")
        add("cells", "Give two factors that increase the rate of diffusion.", "A steeper concentration gradient, higher temperature, or a larger surface area.", mini: "cells-transport")
        add("cells", "Why do plant cells not burst when placed in pure water?", "The rigid cell wall resists the pressure — the cell becomes turgid.", mini: "cells-transport")

        // Photosynthesis (with Welsh translations)
        add("photo", "Write the word equation for photosynthesis.", "Carbon dioxide + water → glucose + oxygen (light energy absorbed by chlorophyll).",
            qcy: "Ysgrifennwch hafaliad geiriau ffotosynthesis.", acy: "Carbon deuocsid + dŵr → glwcos + ocsigen (egni golau yn cael ei amsugno gan gloroffyl).", topic: "Equations")
        add("photo", "Where in the cell does photosynthesis happen?", "In the chloroplasts.",
            qcy: "Ble yn y gell mae ffotosynthesis yn digwydd?", acy: "Yn y cloroplastau.")
        add("photo", "Name three factors that limit the rate of photosynthesis.", "Light intensity, carbon dioxide concentration and temperature.",
            qcy: "Enwch dri ffactor sy'n cyfyngu ar gyfradd ffotosynthesis.", acy: "Arddwysedd golau, crynodiad carbon deuocsid a thymheredd.", topic: "Limiting factors")
        add("photo", "Why does the rate fall at very high temperatures?", "Enzymes controlling photosynthesis become denatured.", topic: "Limiting factors")
        add("photo", "What is the green pigment that absorbs light?", "Chlorophyll.")
        add("photo", "Give three uses of glucose made in photosynthesis.", "Respiration, making starch for storage, making cellulose for cell walls (also proteins and fats).")
        add("photo", "How can you test a leaf for starch?", "Boil in water, then in ethanol to remove chlorophyll, rinse, add iodine — blue-black shows starch.", topic: "Practical")
        add("photo", "What is the role of stomata?", "Allow carbon dioxide to diffuse into the leaf and oxygen out; guard cells control opening.")

        // Atomic Structure
        add("atoms", "State the relative charge and mass of a proton, neutron and electron.", "Proton +1, mass 1. Neutron 0, mass 1. Electron −1, mass ≈ 1/1840.")
        add("atoms", "What does the atomic number tell you?", "The number of protons in the nucleus (equal to the number of electrons in a neutral atom).")
        add("atoms", "What does the mass number tell you?", "The total number of protons and neutrons.")
        add("atoms", "What is an isotope?", "Atoms of the same element with the same number of protons but different numbers of neutrons.")
        add("atoms", "What is the electronic configuration of sodium (Z = 11)?", "2, 8, 1")
        add("atoms", "Why do elements in the same group react similarly?", "They have the same number of electrons in their outer shell.")
        add("atoms", "How many electrons can the first and second shells hold?", "First shell: 2. Second shell: 8.")
        add("atoms", "Why are noble gases unreactive?", "They have a full outer shell of electrons, so they don't need to gain, lose or share electrons.")

        // Electric Circuits
        add("circuits", "State the equation linking charge, current and time.", "Q = I × t (charge in coulombs, current in amps, time in seconds).", topic: "Equations")
        add("circuits", "State Ohm's law as an equation.", "V = I × R", topic: "Equations")
        add("circuits", "How does current behave in a series circuit?", "Current is the same at every point.")
        add("circuits", "How does potential difference behave in a parallel circuit?", "The p.d. across each branch is the same as the supply p.d.")
        add("circuits", "What happens to the resistance of a filament lamp as current increases?", "It increases, because the filament gets hotter.")
        add("circuits", "What happens to the resistance of an LDR in bright light?", "It decreases.")
        add("circuits", "State two equations for electrical power.", "P = V × I and P = I² × R", topic: "Equations")
        add("circuits", "How do you calculate total resistance in series?", "Add them: R_total = R₁ + R₂ + …")

        // Weimar Republic
        add("weimar", "Why was the Treaty of Versailles hated in Germany?", "Seen as a 'Diktat': war guilt clause, £6.6bn reparations, loss of territory and army limited to 100,000 men.")
        add("weimar", "What was Article 48?", "Allowed the President to rule by decree in an emergency — a weakness later exploited.")
        add("weimar", "What caused hyperinflation in 1923?", "The government printed money to pay striking workers after France occupied the Ruhr.")
        add("weimar", "Who was Gustav Stresemann?", "Chancellor (1923) then Foreign Minister who led recovery: Rentenmark, Dawes Plan, Locarno and League of Nations membership.")
        add("weimar", "What was the Dawes Plan (1924)?", "US loans of 800 million marks and a reorganised reparations schedule.")
        add("weimar", "What was the Spartacist Uprising?", "A failed communist revolt in Berlin in January 1919, crushed by the Freikorps.")
        add("weimar", "What was the Kapp Putsch (1920)?", "A right-wing attempt to seize Berlin, defeated by a general strike of workers.")
        add("weimar", "Why are 1924–29 called the 'Golden Age'?", "Economic recovery, international acceptance and a flourishing of culture and the arts.")

        // Rise of the Nazis
        add("nazis", "How did the Wall Street Crash affect Germany?", "US loans were recalled; unemployment rose to around 6 million by 1932.")
        add("nazis", "When did Hitler become Chancellor?", "30 January 1933.")
        add("nazis", "What was the significance of the Reichstag Fire?", "Blamed on a communist; Hitler used it to pass the emergency decree suspending civil liberties.")
        add("nazis", "What did the Enabling Act (March 1933) do?", "Gave Hitler the power to make laws without the Reichstag for four years.")
        add("nazis", "What was the Night of the Long Knives?", "June 1934: Hitler purged the SA leadership, including Ernst Röhm, to win army support.")
        add("nazis", "What happened in August 1934?", "President Hindenburg died; Hitler combined the roles to become Führer and the army swore an oath to him.")
        add("nazis", "Give two reasons the Nazis gained support.", "Propaganda led by Goebbels, promises of work and bread, fear of communism, and Hitler's speaking skills.")
        add("nazis", "What was the Munich Putsch (1923)?", "Hitler's failed attempt to seize power in Bavaria; he was jailed and wrote Mein Kampf.")

        // Quadratics
        add("quad", "Factorise x² + 5x + 6", "(x + 2)(x + 3)")
        add("quad", "State the quadratic formula.", "x = (−b ± √(b² − 4ac)) / 2a")
        add("quad", "Solve x² − 9 = 0", "x = 3 or x = −3 (difference of two squares).")
        add("quad", "Complete the square: x² + 6x + 2", "(x + 3)² − 7")
        add("quad", "What does the discriminant b² − 4ac tell you?", "> 0: two real roots. = 0: one repeated root. < 0: no real roots.")
        add("quad", "Factorise 2x² + 7x + 3", "(2x + 1)(x + 3)")
        add("quad", "How do you find the turning point of y = (x + a)² + b?", "The turning point is (−a, b).")
        add("quad", "Solve x² − 4x − 5 = 0", "(x − 5)(x + 1) = 0, so x = 5 or x = −1.")

        return all
    }()
}
