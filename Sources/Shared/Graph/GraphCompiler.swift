import Foundation

/// Trasforma un'espressione in una funzione veloce da calcolare. I valori delle variabili stanno in "caselle" numerate.
nonisolated struct GraphFunction: Sendable {
    typealias Slots = UnsafeMutablePointer<Double>
    typealias Eval = @Sendable (Slots) -> Double

    let eval: Eval
    let slotCount: Int

    /// Calcola con le caselle date all'inizio (di solito x, oppure x e y).
    func callAsFunction(_ a: Double, _ b: Double = 0) -> Double {
        withUnsafeTemporaryAllocation(of: Double.self, capacity: slotCount) { buffer in
            buffer.initialize(repeating: 0)
            buffer[0] = a
            if slotCount > 1 { buffer[1] = b }
            return eval(buffer.baseAddress!)
        }
    }
}

nonisolated struct GraphScope: Sendable {
    /// f → (variabile, corpo)
    var functions: [String: (variable: String, body: GraphExpr)] = [:]
    var constants: [String: Double] = [:]
}

nonisolated struct GraphCompiler {
    private typealias Eval = GraphFunction.Eval
    private var slots: [String: Int]
    private var count: Int
    private let scope: GraphScope
    private var calls = 0

    /// `variables` occupano le prime caselle, in ordine.
    static func compile(_ e: GraphExpr, variables: [String], scope: GraphScope = GraphScope()) throws(GraphProblem) -> GraphFunction {
        var compiler = GraphCompiler(slots: Dictionary(uniqueKeysWithValues: variables.enumerated().map { ($1, $0) }), count: max(2, variables.count), scope: scope)
        let eval = try compiler.make(e)
        return GraphFunction(eval: eval, slotCount: compiler.count)
    }

    private init(slots: [String: Int], count: Int, scope: GraphScope) {
        self.slots = slots
        self.count = count
        self.scope = scope
    }

    private mutating func bind<T>(_ name: String, _ work: (inout GraphCompiler, Int) throws(GraphProblem) -> T) throws(GraphProblem) -> T {
        let old = slots[name], slot = count
        count += 1
        slots[name] = slot
        defer { slots[name] = old }
        return try work(&self, slot)
    }

    private mutating func make(_ e: GraphExpr) throws(GraphProblem) -> Eval {
        // Parti costanti: si calcolano una volta sola.
        if e.names.isEmpty, e.isPlain, e.children.count > 0 {
            let raw = try build(e)
            var none = [Double](repeating: 0, count: max(count, 2))
            let value = none.withUnsafeMutableBufferPointer { raw($0.baseAddress!) }
            return { _ in value }
        }
        return try build(e)
    }

    private mutating func build(_ e: GraphExpr) throws(GraphProblem) -> Eval {
        switch e {
        case .num(let n): return { _ in n }
        case .name(let name):
            if let slot = slots[name] { return { $0[slot] } }
            if let value = scope.constants[name] { return { _ in value } }
            switch name {
            case "e": return { _ in M_E }
            case "pi": return { _ in .pi }
            case "infty": return { _ in .infinity }
            default: throw GraphProblem(text: "«\(name)» non ha un valore")
            }
        case .add(let a, let b): let a = try make(a), b = try make(b); return { a($0) + b($0) }
        case .sub(let a, let b): let a = try make(a), b = try make(b); return { a($0) - b($0) }
        case .mul(let a, let b): let a = try make(a), b = try make(b); return { a($0) * b($0) }
        case .div(let a, let b): let a = try make(a), b = try make(b); return { a($0) / b($0) }
        case .neg(let a): let a = try make(a); return { -a($0) }
        case .pow(let a, let b): return try power(a, b)
        case .call(let name, let args): return try call(name, args)
        case .user(let name, let primes, let argument):
            guard let f = scope.functions[name] else {
                // a(x+1) con a numero: è un prodotto.
                if primes == 0, slots[name] != nil || scope.constants[name] != nil { return try make(.mul(.name(name), argument)) }
                throw GraphProblem(text: "\(name) non è definita: scrivi una riga «\(name)(x) = …»")
            }
            calls += 1
            defer { calls -= 1 }
            guard calls < 12 else { throw GraphProblem(text: "\(name) è definita con sé stessa") }
            let argument = try make(argument)
            var body = f.body
            for _ in 0..<primes { body = body.derived(by: f.variable, scope) }
            // Il corpo vede solo la sua variabile, non quelle di chi la chiama.
            let outer = slots
            slots = [:]
            defer { slots = outer }
            return try bind(f.variable) { compiler, slot throws(GraphProblem) in
                let body = try compiler.make(body)
                return { s in s[slot] = argument(s); return body(s) }
            }
        case .sum(let v, let from, let to, let body), .product(let v, let from, let to, let body):
            let from = try make(from), to = try make(to)
            let isSum = if case .sum = e { true } else { false }
            return try bind(v) { compiler, slot throws(GraphProblem) in
                let body = try compiler.make(body)
                return { s in
                    let a = from(s), b = to(s)
                    let f = { (n: Double) -> Double in s[slot] = n; return body(s) }
                    return isSum ? GraphNumerics.sum(from: a, to: b, f) : GraphNumerics.product(from: a, to: b, f)
                }
            }
        case .integral(let v, let from?, let to?, let body):
            let from = try make(from), to = try make(to)
            return try bind(v) { compiler, slot throws(GraphProblem) in
                let body = try compiler.make(body)
                return { s in GraphNumerics.integral(from: from(s), to: to(s)) { s[slot] = $0; return body(s) } }
            }
        case .integral(let v, _, _, let body):
            // Primitiva che vale 0 in 0 (o in 1, se in 0 la funzione non esiste).
            let upper = try make(.name(v))
            return try bind(v) { compiler, slot throws(GraphProblem) in
                let body = try compiler.make(body)
                return { s in
                    let x = upper(s)
                    let f = { (t: Double) -> Double in s[slot] = t; return body(s) }
                    let start = f(0).isFinite ? 0.0 : f(1).isFinite && x > 0 ? 1 : f(-1).isFinite && x < 0 ? -1 : 0
                    return GraphNumerics.integral(from: start, to: x, f)
                }
            }
        case .limit(let v, let to, let side, let body):
            let to = try make(to)
            let whole = ["n", "k", "m", "N"].contains(v)
            return try bind(v) { compiler, slot throws(GraphProblem) in
                let body = try compiler.make(body)
                return { s in GraphNumerics.limit(at: to(s), side: side, whole: whole) { s[slot] = $0; return body(s) } }
            }
        case .derivative(let v, let order, let body):
            var body = body
            for _ in 0..<order { body = body.derived(by: v, scope) }
            return try make(body)
        case .compare(let a, let sign, let b):
            let a = try make(a), b = try make(b)
            switch sign {
            case "<": return { a($0) < b($0) ? 1 : 0 }
            case ">": return { a($0) > b($0) ? 1 : 0 }
            case "<=": return { a($0) <= b($0) ? 1 : 0 }
            case ">=": return { a($0) >= b($0) ? 1 : 0 }
            case "!=": return { a($0) != b($0) ? 1 : 0 }
            default: return { a($0) == b($0) ? 1 : 0 }
            }
        case .cases(let list):
            var parts: [(Eval, [Eval])] = []
            for item in list {
                var conditions: [Eval] = []
                for condition in item.conditions { conditions.append(try make(condition)) }
                parts.append((try make(item.value), conditions))
            }
            let ready = parts
            return { s in
                for (value, conditions) in ready where conditions.allSatisfy({ $0(s) != 0 }) { return value(s) }
                return .nan
            }
        }
    }

    private mutating func power(_ base: GraphExpr, _ exponent: GraphExpr) throws(GraphProblem) -> Eval {
        let a = try make(base)
        if exponent == .num(2) { return { let v = a($0); return v * v } }
        if exponent == .num(3) { return { let v = a($0); return v * v * v } }
        // Radici dispari di numeri negativi: x^(1/3) esiste anche a sinistra dello zero.
        if case .div(.num(let p), .num(let q)) = exponent, q.truncatingRemainder(dividingBy: 2) != 0, q == q.rounded(), p == p.rounded(), q != 0 {
            let even = p.truncatingRemainder(dividingBy: 2) == 0
            return { let v = a($0); return v < 0 ? (even ? 1 : -1) * Foundation.pow(-v, p / q) : Foundation.pow(v, p / q) }
        }
        if base == .name("e") { let b = try make(exponent); return { Foundation.exp(b($0)) } }
        let b = try make(exponent)
        return { Foundation.pow(a($0), b($0)) }
    }

    private mutating func call(_ name: String, _ args: [GraphExpr]) throws(GraphProblem) -> Eval {
        var values: [Eval] = []
        for arg in args { values.append(try make(arg)) }
        let a = values[0]
        if name == "min" || name == "max" {
            let all = values, low = name == "min"
            return { s in all.dropFirst().reduce(all[0](s)) { low ? Swift.min($0, $1(s)) : Swift.max($0, $1(s)) } }
        }
        if values.count > 1 {
            let b = values[1]
            switch name {
            case "logb": return { log(a($0)) / log(b($0)) }
            case "mod": return { let x = a($0), m = b($0); return x - m * (x / m).rounded(.down) }
            default:
                return { s in
                    let v = a(s), n = b(s)
                    return v < 0 && n == n.rounded() && n.truncatingRemainder(dividingBy: 2) != 0 ? -Foundation.pow(-v, 1 / n) : Foundation.pow(v, 1 / n)
                }
            }
        }
        switch name {
        case "sin": return { sin(a($0)) }
        case "cos": return { cos(a($0)) }
        case "tan": return { tan(a($0)) }
        case "cot": return { 1 / tan(a($0)) }
        case "sec": return { 1 / cos(a($0)) }
        case "csc": return { 1 / sin(a($0)) }
        case "asin": return { asin(a($0)) }
        case "acos": return { acos(a($0)) }
        case "atan": return { atan(a($0)) }
        case "sinh": return { sinh(a($0)) }
        case "cosh": return { cosh(a($0)) }
        case "tanh": return { tanh(a($0)) }
        case "asinh": return { asinh(a($0)) }
        case "acosh": return { acosh(a($0)) }
        case "atanh": return { atanh(a($0)) }
        case "exp": return { exp(a($0)) }
        case "ln": return { log(a($0)) }
        case "log": return { log10(a($0)) }
        case "sqrt": return { let v = a($0); return v < 0 ? .nan : v.squareRoot() }
        case "cbrt": return { cbrt(a($0)) }
        case "abs": return { Swift.abs(a($0)) }
        case "sign": return { let v = a($0); return v > 0 ? 1 : v < 0 ? -1 : v }
        case "floor": return { floor(a($0)) }
        case "ceil": return { ceil(a($0)) }
        case "round": return { a($0).rounded() }
        case "erf": return { erf(a($0)) }
        case "gamma": return { GraphNumerics.gamma(a($0)) }
        case "fact": return { GraphNumerics.gamma(a($0) + 1) }
        default: throw GraphProblem(text: "Funzione sconosciuta: \(name)")
        }
    }
}

// MARK: - Derivate

nonisolated extension GraphExpr {
    private static func times(_ a: GraphExpr, _ b: GraphExpr) -> GraphExpr {
        if a == .num(0) || b == .num(0) { return .num(0) }
        if a == .num(1) { return b }
        if b == .num(1) { return a }
        return .mul(a, b)
    }
    private static func plus(_ a: GraphExpr, _ b: GraphExpr) -> GraphExpr { a == .num(0) ? b : b == .num(0) ? a : .add(a, b) }
    private static func minus(_ a: GraphExpr, _ b: GraphExpr) -> GraphExpr { b == .num(0) ? a : a == .num(0) ? .neg(b) : .sub(a, b) }

    /// Derivata con le regole dell'analisi; dove una regola non c'è (limiti, funzioni speciali) si calcola con un limite.
    func derived(by x: String, _ scope: GraphScope, depth: Int = 0) -> GraphExpr {
        guard uses(x) else { return .num(0) }
        let d = { (e: GraphExpr) in e.derived(by: x, scope, depth: depth + 1) }
        let numeric = GraphExpr.limit("δ", .num(0), side: 0, .div(.sub(replacing(x, with: .add(.name(x), .name("δ"))), self), .name("δ")))
        guard depth < 40 else { return numeric }
        switch self {
        case .num: return .num(0)
        case .name(let n): return .num(n == x ? 1 : 0)
        case .add(let a, let b): return Self.plus(d(a), d(b))
        case .sub(let a, let b): return Self.minus(d(a), d(b))
        case .neg(let a): return .neg(d(a))
        case .mul(let a, let b): return Self.plus(Self.times(d(a), b), Self.times(a, d(b)))
        case .div(let a, let b):
            if !b.uses(x) { return .div(d(a), b) }
            return .div(Self.minus(Self.times(d(a), b), Self.times(a, d(b))), .pow(b, .num(2)))
        case .pow(let a, let b):
            if !b.uses(x) {
                let lower: GraphExpr = switch b {
                case .num(let n): .num(n - 1)
                case .div(.num(let p), .num(let q)): .div(.num(p - q), .num(q))
                default: .sub(b, .num(1))
                }
                return Self.times(Self.times(b, lower == .num(1) ? a : lower == .num(0) ? .num(1) : .pow(a, lower)), d(a))
            }
            if !a.uses(x) { return Self.times(Self.times(self, a == .name("e") ? .num(1) : .call("ln", [a])), d(b)) }
            return .mul(self, Self.plus(Self.times(d(b), .call("ln", [a])), .div(Self.times(b, d(a)), a)))
        case .call(let name, let args):
            guard let u = args.first, args.dropFirst().allSatisfy({ !$0.uses(x) }) else { return numeric }
            let inner = d(u), square = GraphExpr.pow(u, .num(2)), one = GraphExpr.num(1)
            let outer: GraphExpr
            switch name {
            case "sin": outer = .call("cos", [u])
            case "cos": outer = .neg(.call("sin", [u]))
            case "tan": outer = .div(one, .pow(.call("cos", [u]), .num(2)))
            case "cot": outer = .neg(.div(one, .pow(.call("sin", [u]), .num(2))))
            case "asin": outer = .div(one, .call("sqrt", [.sub(one, square)]))
            case "acos": outer = .neg(.div(one, .call("sqrt", [.sub(one, square)])))
            case "atan": outer = .div(one, .add(one, square))
            case "sinh": outer = .call("cosh", [u])
            case "cosh": outer = .call("sinh", [u])
            case "tanh": outer = .div(one, .pow(.call("cosh", [u]), .num(2)))
            case "exp": outer = self
            // ln|x| e ln x hanno la stessa formula, ma ln x esiste solo per x > 0: il dominio resta quello della funzione.
            case "ln": outer = .cases([GraphCase(value: .div(one, u), conditions: [.compare(u, ">", .num(0))])])
            case "log": outer = .cases([GraphCase(value: .div(one, .mul(u, .num(M_LN10))), conditions: [.compare(u, ">", .num(0))])])
            case "logb": outer = .cases([GraphCase(value: .div(one, .mul(u, .call("ln", [args[1]]))), conditions: [.compare(u, ">", .num(0))])])
            case "sqrt": outer = .div(one, .mul(.num(2), self))
            case "abs": outer = .div(u, self)
            case "erf": outer = .mul(.num(2 / Double.pi.squareRoot()), .call("exp", [.neg(square)]))
            default: return numeric
            }
            return Self.times(outer, inner)
        case .user(let f, let primes, let a): return Self.times(.user(f, primes: primes + 1, a), d(a))
        case .sum(let v, let from, let to, let body) where v != x && !from.uses(x) && !to.uses(x): return .sum(v, from, to, d(body))
        case .integral(let v, let from?, let to?, let body):
            // Regola di Leibniz.
            let ends = Self.minus(Self.times(body.replacing(v, with: to), d(to)), Self.times(body.replacing(v, with: from), d(from)))
            return v != x && body.uses(x) ? Self.plus(ends, .integral(v, from, to, d(body))) : ends
        case .integral(let v, _, _, let body) where v == x: return body
        case .derivative(let v, let order, let body) where v == x: return .derivative(v, order + 1, body)
        case .cases(let list): return .cases(list.map { GraphCase(value: d($0.value), conditions: $0.conditions) })
        default: return numeric
        }
    }

    func replacing(_ x: String, with new: GraphExpr) -> GraphExpr {
        let r = { (e: GraphExpr) in e.replacing(x, with: new) }
        switch self {
        case .num: return self
        case .name(let n): return n == x ? new : self
        case .add(let a, let b): return .add(r(a), r(b))
        case .sub(let a, let b): return .sub(r(a), r(b))
        case .mul(let a, let b): return .mul(r(a), r(b))
        case .div(let a, let b): return .div(r(a), r(b))
        case .pow(let a, let b): return .pow(r(a), r(b))
        case .neg(let a): return .neg(r(a))
        case .call(let f, let args): return .call(f, args.map(r))
        case .user(let f, let p, let a): return .user(f, primes: p, r(a))
        case .sum(let v, let a, let b, let c): return .sum(v, r(a), r(b), v == x ? c : r(c))
        case .product(let v, let a, let b, let c): return .product(v, r(a), r(b), v == x ? c : r(c))
        case .integral(let v, let a?, let b?, let c): return .integral(v, r(a), r(b), v == x ? c : r(c))
        case .integral(let v, _, _, let c):
            guard v == x else { return .integral(v, nil, nil, r(c)) }
            return .integral("τ", c.replacing(v, with: .name("τ")).start, new, c.replacing(v, with: .name("τ")))
        case .limit(let v, let a, let side, let c): return .limit(v, r(a), side: side, v == x ? c : r(c))
        case .derivative(let v, let n, let c):
            guard v == x else { return .derivative(v, n, r(c)) }
            var body = c
            for _ in 0..<n { body = body.derived(by: v, GraphScope()) }
            return body.replacing(x, with: new)
        case .compare(let a, let s, let b): return .compare(r(a), s, r(b))
        case .cases(let list): return .cases(list.map { GraphCase(value: r($0.value), conditions: $0.conditions.map(r)) })
        }
    }

    private var start: GraphExpr {
        guard let f = try? GraphCompiler.compile(self, variables: ["τ"]) else { return .num(0) }
        return .num(f(0).isFinite ? 0 : 1)
    }
}

// MARK: - Calcolo numerico

nonisolated enum GraphNumerics {
    static func gamma(_ x: Double) -> Double {
        if x <= 0, x == x.rounded() { return .nan }
        return tgamma(x)
    }

    static func sum(from a: Double, to b: Double, _ f: (Double) -> Double) -> Double {
        let a = a.rounded()
        guard a.isFinite, !b.isNaN else { return .nan }
        if b.isFinite {
            let b = (b + 1e-9).rounded(.down)
            guard b - a <= 200_000 else { return .nan }
            var total = 0.0, n = a
            while n <= b { total += f(n); n += 1 }
            return total
        }
        guard b > 0 else { return .nan }
        // Serie: si somma a tratti che raddoppiano e si guarda come cambia il totale.
        var total = 0.0, n = a, sums: [Double] = [], small = 0
        var early = 0.0, late = 0.0
        for step in 0..<9 {
            let count = step == 0 ? 16.0 : 16 * Foundation.pow(2, Double(step - 1))
            late = 0
            for i in 0..<Int(count) {
                let term = f(n)
                guard term.isFinite else { return .nan }
                total += term
                n += 1
                if Double(i) >= count / 2 { late = max(late, abs(term)) }
                small = abs(term) <= 1e-16 * max(1, abs(total)) ? small + 1 : 0
                if small >= 12 { return total }
            }
            guard abs(total) < 1e200 else { return total }
            if step == 6 { early = late }
            sums.append(total)
        }
        // I termini non vanno a zero: la serie non converge.
        if late > 0.6 * early, late > 1e-12 { return sums[8] > sums[7] && sums[7] > sums[6] ? .infinity : sums[8] < sums[7] && sums[7] < sums[6] ? -.infinity : .nan }
        let d1 = sums[7] - sums[6], d2 = sums[8] - sums[7], d0 = sums[6] - sums[5], before0 = sums[5] - sums[4]
        if abs(d2) < 1e-13 * max(1, abs(total)) { return total }
        let r0 = d0 / before0, r1 = d1 / d0, r2 = d2 / d1
        if r0 > 0, r1 > 0, r2 > 0, abs(r1 - r2) < 0.03, abs(r0 - r1) < 0.06 {
            if r2 > 0.985 { return d2 > 0 ? .infinity : -.infinity }
            // Coda che si riduce in modo regolare: due passi di accelerazione.
            let before = sums[7] + d1 * r1 / (1 - r1), after = sums[8] + d2 * r2 / (1 - r2)
            let gain = r2 / 2
            return after + (after - before) * gain / (1 - gain)
        }
        // Segni alterni: la media delle ultime somme elimina l'oscillazione.
        let next = f(n)
        if next * f(n + 1) < 0 {
            let s1 = total + next, s2 = s1 + f(n + 1), s3 = s2 + f(n + 2)
            return (total + 3 * s1 + 3 * s2 + s3) / 8
        }
        return total
    }

    static func product(from a: Double, to b: Double, _ f: (Double) -> Double) -> Double {
        let a = a.rounded()
        guard a.isFinite, !b.isNaN, b.isInfinite || b - a <= 200_000 else { return .nan }
        let end = b.isInfinite ? a + 4095 : (b + 1e-9).rounded(.down)
        var total = 1.0, n = a, half = 1.0
        while n <= end {
            total *= f(n)
            if !total.isFinite { return total }
            if n == a + 2047 { half = total }
            n += 1
        }
        guard b.isInfinite else { return total }
        return abs(total - half) < 1e-13 ? total : 2 * total - half
    }

    // Nodi e pesi di Gauss-Kronrod 7-15.
    private static let nodes = [0.991455371120812639206854697526329, 0.949107912342758524526189684047851, 0.864864423359769072789712788640926, 0.741531185599394439863864773280788, 0.586087235467691130294144845693013, 0.405845151377397166906606412076961, 0.207784955007898467600689403773245, 0]
    private static let kronrod = [0.022935322010529224963732008058970, 0.063092092629978553290700663189204, 0.104790010322250183839876322541518, 0.140653259715525918745189590510238, 0.169004726639267902826583426598550, 0.190350578064785409913256402421014, 0.204432940075298892414161999234649, 0.209482141084727828012999174891714]
    private static let gauss = [0.129484966168869693270611432679082, 0.279705391489276667901467771423780, 0.381830050505118944950369775488975, 0.417959183673469387755102040816327]

    static func integral(from a: Double, to b: Double, _ f: (Double) -> Double) -> Double {
        guard !a.isNaN, !b.isNaN else { return .nan }
        if a == b { return 0 }
        if a > b { return -integral(from: b, to: a, f) }
        if a.isInfinite || b.isInfinite {
            // Si porta tutto su un intervallo finito.
            if a.isInfinite, b.isInfinite {
                return adaptive(-1, 1) { t in let u = 1 - t * t; return f(t / u) * (1 + t * t) / (u * u) }
            }
            return b.isInfinite
                ? adaptive(0, 1) { t in let u = 1 - t; return f(a + t / u) / (u * u) }
                : adaptive(0, 1) { t in let u = 1 - t; return f(b - t / u) / (u * u) }
        }
        return adaptive(a, b, f)
    }

    private static func adaptive(_ a: Double, _ b: Double, _ f: (Double) -> Double) -> Double {
        func rule(_ a: Double, _ b: Double) -> (a: Double, b: Double, value: Double, error: Double) {
            let c = (a + b) / 2, h = (b - a) / 2
            var k = 0.0, g = 0.0
            for i in 0..<8 {
                let v: Double
                if i == 7 { v = f(c) } else { v = f(c - h * nodes[i]) + f(c + h * nodes[i]) }
                k += kronrod[i] * v
                if i % 2 == 1 { g += gauss[i / 2] * v }
            }
            return (a, b, k * h, abs(k - g) * h)
        }
        var parts = [rule(a, b)]
        var value = parts[0].value, error = parts[0].error
        for _ in 0..<120 {
            guard value.isFinite || parts.count < 8 else { return .nan }
            if value.isFinite, error <= 1e-10 * max(1, abs(value)) { return value }
            // Si divide il pezzo con l'errore più grande.
            let worst = parts.indices.max { (parts[$0].error.isNaN ? .infinity : parts[$0].error) < (parts[$1].error.isNaN ? .infinity : parts[$1].error) }!
            let part = parts.remove(at: worst)
            // Mai a metà esatta: una discontinuità nel centro darebbe sempre lo stesso punto.
            let middle = part.a + (part.b - part.a) * (part.value.isFinite ? 0.5 : 0.4871)
            guard middle > part.a, middle < part.b else { return error < 1e-6 * max(1, abs(value)) ? value : .nan }
            parts.append(rule(part.a, middle))
            parts.append(rule(middle, part.b))
            value = parts.reduce(0) { $0 + $1.value }
            error = parts.reduce(0) { $0 + $1.error }
        }
        return error <= 1e-3 * max(0.1, abs(value)) ? value : .nan
    }

    static func limit(at a: Double, side: Int, whole: Bool, _ f: (Double) -> Double) -> Double {
        guard !a.isNaN else { return .nan }
        if a.isInfinite {
            let s = a > 0 ? 1.0 : -1
            if whole {
                // Successioni: n pari e dispari devono andare allo stesso valore.
                return agree(approach { f(s * (1 / $0).rounded()) }, approach { f(s * ((1 / $0).rounded() + 1)) })
            }
            return approach { f(s / $0) }
        }
        let scale = max(1, abs(a))
        if side != 0 { return approach { f(a + Double(side) * $0 * scale) } }
        return agree(approach { f(a + $0 * scale) }, approach { f(a - $0 * scale) })
    }

    private static func agree(_ a: Double, _ b: Double) -> Double {
        if a.isInfinite || b.isInfinite { return a == b ? a : .nan }
        return abs(a - b) <= 1e-5 * max(1, abs(a)) ? (a + b) / 2 : .nan
    }

    /// Valore di g(h) per h → 0⁺: h si dimezza e l'estrapolazione di Richardson accelera; ci si ferma appena il risultato è stabile,
    /// prima che gli arrotondamenti lo rovinino.
    private static func approach(_ g: (Double) -> Double) -> Double {
        var table: [[Double]] = [], raw: [Double] = []
        var best = (value: Double.nan, error: Double.infinity)
        for k in 0..<44 {
            let v = g(Foundation.pow(2, -Double(k + 3)))
            raw.append(v)
            guard v.isFinite else {
                if v.isInfinite, raw.count > 3, raw.suffix(3).allSatisfy({ $0 == v }) { return v }
                table = []
                continue
            }
            var row = [v]
            if let last = table.last {
                for j in 0..<min(last.count, 6) {
                    let p = Foundation.pow(2, Double(j + 1))
                    row.append((p * row[j] - last[j]) / (p - 1))
                }
                for j in 0..<min(last.count, row.count) {
                    let error = abs(row[j] - last[j])
                    if error < best.error { best = (row[j], error) }
                }
            }
            table.append(row)
            if table.count >= 4, best.error <= 1e-11 * max(1, abs(best.value)) { break }
        }
        let tail = raw.suffix(12)
        // Cresce senza fermarsi: infinito.
        if best.error > 1e-7 * max(1, abs(best.value)) || abs(best.value) > 1e8 {
            let pairs = zip(tail, tail.dropFirst())
            if tail.count == 12, let first = tail.first, let last = tail.last, abs(last) > 20 || abs(last) > 1.2 * abs(first) {
                if pairs.allSatisfy({ $0.1 >= $0.0 }), last > 0 { return .infinity }
                if pairs.allSatisfy({ $0.1 <= $0.0 }), last < 0 { return -.infinity }
            }
        }
        return best.error <= 1e-5 * max(1, abs(best.value)) ? best.value : .nan
    }
}
