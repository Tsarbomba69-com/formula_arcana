package logic

import "core:strings"

// ---- Lexer -----------------------------------------------------------------

@(private = "file")
Token_Kind :: enum {
	End,
	Var,
	Const,
	Not,
	And,
	Or,
	Implies,
	Iff,
	Open,
	Close,
}

@(private = "file")
Token :: struct {
	kind:  Token_Kind,
	name:  u8, // Var
	value: bool, // Const
}

@(private = "file")
Lexer :: struct {
	src: string,
	pos: int,
}

// Every spelling of each symbol token, Unicode first.
@(private = "file")
SYMBOLS := [?]struct {
	text:  string,
	token: Token,
} {
	{"¬", {kind = .Not}},
	{"~", {kind = .Not}},
	{"!", {kind = .Not}},
	{"∧", {kind = .And}},
	{"&", {kind = .And}},
	{"∨", {kind = .Or}},
	{"|", {kind = .Or}},
	{"→", {kind = .Implies}},
	{"->", {kind = .Implies}},
	{"↔", {kind = .Iff}},
	{"<->", {kind = .Iff}},
	{"⊤", {kind = .Const, value = true}},
	{"T", {kind = .Const, value = true}},
	{"⊥", {kind = .Const, value = false}},
	{"F", {kind = .Const, value = false}},
	{"(", {kind = .Open}},
	{")", {kind = .Close}},
}

// The next token, or ok == false at a character no token starts with.
@(private = "file")
next_token :: proc(l: ^Lexer) -> (tok: Token, ok: bool) {
	for l.pos < len(l.src) && strings.is_space(rune(l.src[l.pos])) { l.pos += 1 }
	if l.pos >= len(l.src) { return {kind = .End}, true }
	rest := l.src[l.pos:]
	if c := rest[0]; c >= 'a' && c <= 'z' {
		l.pos += 1
		return {kind = .Var, name = c}, true
	}
	for s in SYMBOLS {
		if strings.has_prefix(rest, s.text) {
			l.pos += len(s.text)
			return s.token, true
		}
	}
	return {}, false
}

// ---- Parser ----------------------------------------------------------------

@(private = "file")
Parser :: struct {
	lexer: Lexer,
	peek:  Token,
	f:     Formula,
	err:   Parse_Error,
	depth: int,
}

// Deep enough for any formula that fits the arena; stops runaway brackets.
@(private = "file")
MAX_DEPTH :: MAX_NODES * 2

// Parses one formula (syntax in types.odin). On any error the formula is the
// zero value. Whitespace between tokens is ignored.
parse_formula :: proc(src: string) -> (f: Formula, err: Parse_Error) {
	if err = scan(src); err != .None { return {}, err }
	p := Parser {
		lexer = {src = src},
	}
	advance(&p)
	root := parse_iff(&p)
	if p.err == .None && p.peek.kind != .End {
		p.err = .Unexpected_Character // two operands with no connective: "p q"
	}
	if p.err != .None { return {}, p.err }
	p.f.root = root
	return p.f, .None
}

// Pass 1, before building anything: every character starts a token, the
// brackets balance, and there are few enough distinct letters.
@(private = "file")
scan :: proc(src: string) -> Parse_Error {
	l := Lexer {
		src = src,
	}
	depth, tokens := 0, 0
	letters: Var_Set
	for {
		tok, ok := next_token(&l)
		if !ok { return .Unexpected_Character }
		#partial switch tok.kind {
		case .End:
			if tokens == 0 { return .Empty }
			if depth != 0 { return .Unbalanced_Parens }
			if card(letters) > MAX_VARIABLES { return .Too_Many_Variables }
			return .None
		case .Var: letters += {rune(tok.name)}
		case .Open: depth += 1
		case .Close:
			depth -= 1
			if depth < 0 { return .Unbalanced_Parens }
		}
		tokens += 1
	}
}

@(private = "file")
advance :: proc(p: ^Parser) {
	tok, ok := next_token(&p.lexer)
	if !ok {tok = {
			kind = .End,
		}} // scan() already ruled this out
	p.peek = tok
}

@(private = "file")
add_node :: proc(p: ^Parser, n: Formula_Node) -> Formula_Id {
	if p.err != .None { return NO_FORMULA }
	if p.f.count >= MAX_NODES {
		p.err = .Too_Many_Nodes
		p.f.overflow = true
		return NO_FORMULA
	}
	id := Formula_Id(p.f.count)
	p.f.nodes[id] = n
	p.f.count += 1
	return id
}

// iff := implies [↔ implies]     (no chaining)
@(private = "file")
parse_iff :: proc(p: ^Parser) -> Formula_Id {
	left := parse_implies(p)
	if p.err != .None || p.peek.kind != .Iff { return left }
	advance(p)
	right := parse_implies(p)
	if p.err == .None && p.peek.kind == .Iff {
		p.err = .Chained_Biconditional
		return NO_FORMULA
	}
	return add_node(p, Bin{op = .Iff, left = left, right = right})
}

// implies := or [→ implies]      (groups to the right)
@(private = "file")
parse_implies :: proc(p: ^Parser) -> Formula_Id {
	left := parse_or(p)
	if p.err != .None || p.peek.kind != .Implies { return left }
	advance(p)
	right := parse_implies(p)
	return add_node(p, Bin{op = .Implies, left = left, right = right})
}

// or := and {∨ and}              (groups to the left)
@(private = "file")
parse_or :: proc(p: ^Parser) -> Formula_Id {
	left := parse_and(p)
	for p.err == .None && p.peek.kind == .Or {
		advance(p)
		right := parse_and(p)
		left = add_node(p, Bin{op = .Or, left = left, right = right})
	}
	return left
}

// and := unary {∧ unary}         (groups to the left)
@(private = "file")
parse_and :: proc(p: ^Parser) -> Formula_Id {
	left := parse_unary(p)
	for p.err == .None && p.peek.kind == .And {
		advance(p)
		right := parse_unary(p)
		left = add_node(p, Bin{op = .And, left = left, right = right})
	}
	return left
}

// unary := ¬ unary | letter | constant | ( iff )
@(private = "file")
parse_unary :: proc(p: ^Parser) -> Formula_Id {
	if p.err != .None { return NO_FORMULA }
	p.depth += 1
	defer p.depth -= 1
	if p.depth > MAX_DEPTH {
		p.err = .Too_Many_Nodes
		return NO_FORMULA
	}
	tok := p.peek
	#partial switch tok.kind {
	case .Not:
		advance(p)
		operand := parse_unary(p)
		return add_node(p, Not{operand = operand})
	case .Var:
		advance(p)
		return add_node(p, Var{name = tok.name})
	case .Const:
		advance(p)
		return add_node(p, Const{value = tok.value})
	case .Open:
		advance(p)
		inner := parse_iff(p)
		if p.err != .None { return NO_FORMULA }
		if p.peek.kind != .Close {
			p.err = .Unexpected_Character // "(p q)"
			return NO_FORMULA
		}
		advance(p)
		return inner
	}
	p.err = .Expected_Formula // end, ")" or a connective where an operand belongs
	return NO_FORMULA
}
