package algebra

import "../engine"

@(private = "package")
w_int :: proc(w: ^engine.Writer, v: i64) {
	tmp: [24]u8
	engine.write(w, alg_int_str(v, &tmp))
}

// Signed, with U+2212 for negatives.
@(private = "package")
w_signed :: proc(w: ^engine.Writer, v: Rational) {
	w_rational_signed(w, v)
}

// Magnitude only: "7/2", "4".
@(private = "package")
w_rational_mag :: proc(w: ^engine.Writer, r: Rational) {
	w_int(w, abs(r.num))
	if r.den != 1 {
		engine.write_byte(w, '/')
		w_int(w, r.den)
	}
}

@(private = "package")
w_rational_signed :: proc(w: ^engine.Writer, r: Rational) {
	if rational_is_negative(r) { engine.write(w, MINUS) }
	w_rational_mag(w, r)
}

@(private = "package")
alg_int_str :: proc(v: i64, tmp: ^[24]u8) -> string {
	if v == 0 { return "0" }
	n := abs(v)
	i := len(tmp)
	for n > 0 {
		i -= 1
		tmp[i] = u8('0' + n % 10)
		n /= 10
	}
	if v < 0 {
		i -= 1
		tmp[i] = '-'
	}
	return string(tmp[i:])
}
// ============================================================================
// Printing
// ============================================================================

@(private = "package")
alg_print_side :: proc(eq: ^Equation, id: Expr_Id, w: ^engine.Writer) {
	list: Sum_List
	alg_collect(eq, id, false, &list)
	for t, i in list.items[:list.count] {
		neg := alg_term_negative(eq, t)
		if i == 0 {
			if neg { engine.write(w, MINUS) }
		} else {
			engine.write(w, neg ? " − " : " + ")
		}
		alg_print_mag(eq, t.node, w)
	}
}

// Prints a term WITHOUT its sign.
@(private = "package")
alg_print_mag :: proc(eq: ^Equation, id: Expr_Id, w: ^engine.Writer) {
	switch n in alg_node(eq, id) {
	case nil:
	case Num: w_rational_mag(w, n.value)
	case Var: engine.write_byte(w, n.name)
	case Bin:
		if n.op != .Mul {
			engine.write(w, "(")
			alg_print_side(eq, id, w)
			engine.write(w, ")")
			return
		}
		if a, ok := alg_node(eq, n.left).(Num); ok {
			if alg_unit_coefficient(eq, a, n.right) {
				alg_print_mag(eq, n.right, w) // 1x → x, 1(x + 2) → (x + 2)
				return
			}
			w_rational_mag(w, a.value)
		} else {
			alg_print_factor(eq, n.left, w)
		}
		if alg_factor_needs_times(eq, n.right) { engine.write(w, " × ") }
		alg_print_factor(eq, n.right, w)
	}
}

// A factor of a product, with its own sign: "x", "(x + 2)", "(−3)".
@(private = "package")
alg_print_factor :: proc(eq: ^Equation, id: Expr_Id, w: ^engine.Writer) {
	if !alg_intrinsic_neg(eq, id) {
		alg_print_mag(eq, id, w) // sums get their parentheses inside alg_print_mag
		return
	}
	engine.write(w, "(")
	engine.write(w, MINUS)
	alg_print_mag(eq, id, w)
	engine.write(w, ")")
}

// Canonical text: spaces around + − =, tight parentheses, coefficient 1 omitted, U+2212 minus.
// The result aliases `buf`.
format_equation :: proc(eq: Equation, buf: []u8) -> string {
	eq := eq
	if eq.count == 0 { return "" }
	w := engine.Writer {
		buf = buf,
	}
	alg_print_side(&eq, eq.lhs, &w)
	if eq.rhs == NO_EXPR { return engine.writer_text(&w) } 	// an expression
	engine.write(&w, " = ")
	alg_print_side(&eq, eq.rhs, &w)
	return engine.writer_text(&w)
}

format_side :: proc(eq: Equation, side: Side, buf: []u8) -> string {
	eq := eq
	if eq.count == 0 { return "" }
	w := engine.Writer {
		buf = buf,
	}
	alg_print_side(&eq, side == .Left ? eq.lhs : eq.rhs, &w)
	return engine.writer_text(&w)
}
@(private = "package")
w_term :: proc(w: ^engine.Writer, t: Term, name: u8) {
	if t.has_var {
		if t.coef == whole_rational(-1) {
			engine.write(w, MINUS)
		} else if t.coef != whole_rational(1) {
			w_signed(w, t.coef)
		}
		engine.write_byte(w, name)
	} else {
		w_signed(w, t.coef)
	}
}

describe_move :: proc(eq: Equation, m: Move) -> (view: Move_View) {
	eq := eq
	name := alg_eq_name(&eq)
	buf: [LABEL_CAP * 2]u8
	w := engine.Writer {
		buf = buf[:],
	}

	// ---- title ----
	#partial switch m.kind {
	case .Distribute:
		engine.write(&w, "Distribute ")
		w_signed(&w, m.operand.coef)
	case .Combine_Constants: engine.write(&w, "Combine constants")
	case .Combine_Like_Terms: engine.write(&w, "Combine like terms")
	case .Multiply_Constants:
		engine.write(&w, "Multiply ")
		alg_print_mag(&eq, m.target, &w)
	case .Add_To_Both:
		engine.write(&w, "Add ")
		w_term(&w, m.operand, name)
	case .Subtract_From_Both:
		engine.write(&w, "Subtract ")
		w_term(&w, m.operand, name)
	case .Divide_Both:
		engine.write(&w, "Divide by ")
		w_signed(&w, m.operand.coef)
	case .Commute: engine.write(&w, "Commute terms")
	case .Swap_Sides: engine.write(&w, "Swap sides")
	case .Multiply_Both:
		engine.write(&w, "Multiply by ")
		w_signed(&w, m.operand.coef)
	case .Apply_Function: if m.operand.coef == whole_rational(2) {
				engine.write(&w, "Square both sides")
			} else {
				engine.write(&w, "Apply function to both sides")
			}
	}
	label_set(&view.action, engine.writer_text(&w))
	engine.writer_reset(&w)
	if m.kind == .Distribute {
		engine.write(&w, "Distributive property")
		label_set(&view.title, engine.writer_text(&w))
	} else {
		label_set(&view.title, label_str(&view.action))
	}
	engine.writer_reset(&w)
	#partial switch m.kind {
	case .Distribute:
		engine.write(&w, DISTRIBUTIVE_ADDITION_RULE)
		label_set(&view.rule, engine.writer_text(&w))
		engine.writer_reset(&w)
		engine.write(&w, DISTRIBUTIVE_SUBTRACTION_RULE)
		label_set(&view.rule_2, engine.writer_text(&w))
	case .Combine_Constants: engine.write(&w, "a + b = c")
	case .Combine_Like_Terms: engine.write(&w, "ax + bx = (a + b)x")
	case .Multiply_Constants: engine.write(&w, "a × b = c")
	case .Add_To_Both: engine.write(&w, "a = b  →  a + c = b + c")
	case .Subtract_From_Both: engine.write(&w, "a = b  →  a − c = b − c")
	case .Divide_Both: engine.write(&w, "a = b  →  a ÷ c = b ÷ c")
	case .Multiply_Both: engine.write(&w, "a = b  →  a × c = b × c")
	case .Apply_Function: engine.write(&w, "a = b  →  f(a) = f(b)")
	case .Commute: engine.write(&w, "a + b = b + a")
	case .Swap_Sides: engine.write(&w, "a = b  →  b = a")
	}
	if m.kind != .Distribute { label_set(&view.rule, engine.writer_text(&w)) }

	// ---- heading ----
	engine.writer_reset(&w)
	#partial switch m.kind {
	case .Distribute:
		engine.write(&w, "AFTER DISTRIBUTING ")
		w_signed(&w, m.operand.coef)
	case .Combine_Constants: engine.write(&w, "AFTER COMBINING CONSTANTS")
	case .Combine_Like_Terms: engine.write(&w, "AFTER COMBINING LIKE TERMS")
	case .Multiply_Constants:
		engine.write(&w, "AFTER MULTIPLYING ")
		alg_print_mag(&eq, m.target, &w)
	case .Add_To_Both:
		engine.write(&w, "AFTER ADDING ")
		w_term(&w, m.operand, name)
	case .Subtract_From_Both:
		engine.write(&w, "AFTER SUBTRACTING ")
		w_term(&w, m.operand, name)
	case .Divide_Both:
		engine.write(&w, "AFTER DIVIDING BY ")
		w_signed(&w, m.operand.coef)
	case .Multiply_Both:
		engine.write(&w, "AFTER MULTIPLYING BY ")
		w_signed(&w, m.operand.coef)
	case .Apply_Function: engine.write(&w, "AFTER APPLYING FUNCTION")
	case .Commute: engine.write(&w, "AFTER COMMUTING TERMS")
	case .Swap_Sides: engine.write(&w, "AFTER SWAPPING SIDES")
	}
	label_set(&view.heading, engine.writer_text(&w))

	// ---- hint ----
	side_word := m.side == .Left ? "left" : "right"
	engine.writer_reset(&w)
	#partial switch m.kind {
	case .Distribute:
		engine.write(&w, "Multiply ")
		w_signed(&w, m.operand.coef)
		engine.write(&w, " into each term in the brackets.")
	case .Combine_Constants:
		engine.write(&w, "Merge the constants on the ")
		engine.write(&w, side_word)
		engine.write(&w, ".")
	case .Combine_Like_Terms:
		engine.write(&w, "Merge the like terms on the ")
		engine.write(&w, side_word)
		engine.write(&w, ".")
	case .Multiply_Constants: engine.write(&w, "Products come before sums: evaluate it first.")
	case .Add_To_Both, .Subtract_From_Both: if m.operand.has_var {
				engine.write(&w, "Cancel the variable on the ")
				engine.write(&w, side_word)
				engine.write(&w, ".")
			} else if m.side == .Left {
				engine.write(&w, "Remove the constant on the left.")
			} else {
				engine.write(&w, "Move the right-hand constant.")
			}
	case .Divide_Both: engine.write(&w, "Divide both sides by the coefficient.")
	case .Multiply_Both: engine.write(&w, "Multiply both sides by the factor.")
	case .Apply_Function: engine.write(&w, "Apply the transformation to both sides.")
	case .Commute: engine.write(&w, "Swap the adjacent signed terms.")
	case .Swap_Sides: engine.write(&w, "Bring the unknown to the left.")
	}
	label_set(&view.hint, engine.writer_text(&w))

	// ---- preview (raw, unsimplified) ----
	engine.writer_reset(&w)
	#partial switch m.kind {
	case .Distribute, .Combine_Constants, .Combine_Like_Terms, .Commute, .Swap_Sides:
		if result, ok := alg_perform(&eq, m); ok {
				out: [LABEL_CAP * 2]u8
				engine.write(&w, format_equation(result, out[:]))
			}
	case .Multiply_Constants: if result, ok := alg_perform(&eq, m); ok {
				out: [LABEL_CAP * 2]u8
				engine.write(&w, format_equation(result, out[:]))
			}
	case .Add_To_Both, .Subtract_From_Both, .Divide_Both, .Multiply_Both:
		op: string
		#partial switch m.kind {
		case .Add_To_Both: op = " + "
		case .Subtract_From_Both: op = " − "
		case .Divide_Both: op = " ÷ "
		case .Multiply_Both: op = " × "
		case .Distribute, .Combine_Constants, .Combine_Like_Terms, .Apply_Function:
		}
		for side in Side {
			out: [LABEL_CAP]u8
			engine.write(&w, format_side(eq, side, out[:]))
			engine.write(&w, op)
			if m.kind == .Divide_Both || m.kind == .Multiply_Both {
				w_signed(&w, m.operand.coef)
			} else {
				w_term(&w, m.operand, name)
			}
			if side == .Left { engine.write(&w, " = ") }
		}
	case .Apply_Function: if result, ok := alg_perform(&eq, m); ok {
				out: [LABEL_CAP * 2]u8
				engine.write(&w, format_equation(result, out[:]))
			}
	}
	label_set(&view.preview, engine.writer_text(&w))
	return
}

// "3(x − 4) becomes 3x − 12." / "−12 + 8 becomes −4."  (history card notes)
explain_move :: proc(eq: Equation, m: Move) -> (note: Label) {
	eq := eq
	name := alg_eq_name(&eq)
	buf: [LABEL_CAP * 2]u8
	w := engine.Writer {
		buf = buf[:],
	}

	#partial switch m.kind {
	case .Distribute:
		info := alg_analyze(&eq, m.side)
		for t in info.items[:info.count] {
			if t.node != m.target || t.kind != .Group { continue }
			original := Spec {
				kind = .Node,
				src  = t.node,
				neg  = t.neg,
			}
			alg_specs_text(&eq, {original}, &w)
			engine.write(&w, " becomes ")
			expanded, _ := alg_expand_group(&eq, t)
			alg_specs_text(&eq, expanded.items[:expanded.count], &w)
			engine.write(&w, ".")
		}

	case .Combine_Constants, .Combine_Like_Terms:
		kind: Spec_Kind = m.kind == .Combine_Constants ? .Const : .Var
		specs := alg_side_specs(&eq, m.side)
		picked: Spec_List
		for s in specs.items[:specs.count] {
			if s.kind == kind { spec_push(&picked, s) }
		}
		alg_specs_text(&eq, picked.items[:picked.count], &w)
		engine.write(&w, " becomes ")
		combined, _ := alg_combine(picked, kind, name)
		alg_specs_text(&eq, combined.items[:combined.count], &w)
		engine.write(&w, ".")

	case .Multiply_Constants:
		alg_print_mag(&eq, m.target, &w)
		engine.write(&w, " becomes ")
		info := alg_analyze(&eq, m.side)
		for t in info.items[:info.count] {
			if t.node == m.target { w_rational_mag(&w, t.value) }
		}
		engine.write(&w, ".")
	case .Add_To_Both:
		engine.write(&w, "Added ")
		w_term(&w, m.operand, name)
		engine.write(&w, " to both sides.")
	case .Subtract_From_Both:
		engine.write(&w, "Subtracted ")
		w_term(&w, m.operand, name)
		engine.write(&w, " from both sides.")
	case .Divide_Both:
		engine.write(&w, "Divided both sides by ")
		w_signed(&w, m.operand.coef)
		engine.write(&w, ".")
	case .Multiply_Both:
		engine.write(&w, "Multiplied both sides by ")
		w_signed(&w, m.operand.coef)
		engine.write(&w, ".")
	case .Apply_Function: engine.write(&w, "Applied function to both sides.")
	case .Commute: engine.write(&w, "Swapped adjacent signed terms.")
	case .Swap_Sides: engine.write(&w, "Swapped the two sides.")
	}
	label_set(&note, engine.writer_text(&w))
	return
}
