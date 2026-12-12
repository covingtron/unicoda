import {buildPieceFromMidi} from '../catalog.js'

const carols = [
    ['01-o-holy-night.mid', 'O Holy Night', 'Adolphe Adam'],
    ['02-silent-night.mid', 'Silent Night', 'Franz Xaver Gruber'],
    ['03-joy-to-the-world.mid', 'Joy to the World', 'Lowell Mason'],
    ['04-angels-we-have-heard-on-high.mid', 'Angels We Have Heard on High', 'Traditional French'],
    ['05-away-in-a-manger.mid', 'Away in a Manger', 'James R. Murray'],
    ['06-god-rest-ye-merry-gentlemen.mid', 'God Rest Ye Merry, Gentlemen', 'Traditional English'],
    ['07-hark-the-herald-angels-sing.mid', 'Hark! The Herald Angels Sing', 'Felix Mendelssohn'],
    ['08-it-came-upon-a-midnight-clear.mid', 'It Came Upon a Midnight Clear', 'Richard S. Willis'],
    ['09-o-come-all-ye-faithful.mid', 'O Come, All Ye Faithful', 'John F. Wade'],
    ['10-o-little-town-of-bethlehem.mid', 'O Little Town of Bethlehem', 'Lewis H. Redner'], // noqa: typos
    ['11-the-first-noel.mid', 'The First Noel', 'Traditional English'],
    ['12-what-child-is-this.mid', 'What Child Is This?', 'Traditional English'],
]

const accents = ['#ff8f98', '#84e5bd', '#ffda85'] // The 2D renderer parses hex pairs.

export const PIECES = await Promise.all(
    carols.map(async ([file, title, composer], index) => {
        const response = await fetch(`songs/${file}`)
        const piece = buildPieceFromMidi(await response.arrayBuffer(), {
            composer,
            idSeed: 4, // Keep the same hand colors across songs.
            marking: 'beginner piano',
            mood: 'Christmas',
            title,
        })
        if (!piece.notes.length) throw new Error(file)
        return {...piece, accent: accents[index % accents.length]}
    }),
)
