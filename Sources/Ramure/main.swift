import AppKit

let args = CommandLine.arguments
if args.contains("--selftest") { exit(SelfTest.run()) }
// ramure --canon dossier carte.ramure : liste ce qui diverge, sans rien écrire.
if args.count > 3, args[1] == "--canon" { exit(SelfTest.canon(args[2], args[3])) }
// ramure --export entrée sortie.(png|gif|pdf|md|mm|opml|ramure) [--nuit] [--mj]
if args.count > 2, args[1] == "--tour" { exit(SelfTest.tour(args[2])) }
if args.count > 3, args[1] == "--export" { exit(SelfTest.export(args[2], args[3], night: args.contains("--nuit"), all: args.contains("--mj"))) }

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()
