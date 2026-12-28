// cargo run --locked -q -p freefall-client-core --example check_rows > rows.jsonl
use freefall_client_core::privacy::{AxNode, MAX_ELEMENTS, TargetBinding, element_table, gate_table};

const APP: TargetBinding = TargetBinding {
    pid: 17,
    start_time: 31,
};

fn node(role: &str, title: &str) -> AxNode {
    AxNode {
        role: role.into(),
        title: Some(title.into()),
        owner: Some(APP),
        rect: [12, 12, 16, 12],
        enabled: true,
        first_read: true,
        ..Default::default()
    }
}

fn mixed(mut seed: u32, count: usize) -> Vec<AxNode> {
    let mut outer = node("window", "Outer   dialog");
    outer.dialog = true;
    let mut inner = node("window", "Inner  确认");
    inner.dialog = true;
    let mut empty = node("group", "");
    empty.dialog = true;
    empty.children.push(node("button", "Inherit"));
    inner.children = vec![node("text", "Line one"), empty, node("button", "OK")];

    // Prune these descendants even though each child belongs to APP.
    for (secure, owner) in [
        (true, Some(APP)),
        (false, Some(TargetBinding { pid: 18, ..APP })),
        (false, Some(TargetBinding { start_time: 32, ..APP })),
        (false, None),
    ] {
        for offscreen in [false, true] {
            let mut field = node("field", "HIDDEN_MARKER");
            field.secure = secure;
            field.owner = owner;
            field.offscreen = offscreen;
            field.value = Some("HIDDEN_MARKER".into());
            field.children.push(node("text", "HIDDEN_MARKER"));
            outer.children.push(field);
        }
    }
    outer.children.push(inner);
    for i in 0..count {
        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
        let v = seed >> 8;
        let role = ["button", "field", "link", "text", "image", "checkbox"][(v % 6) as usize];
        let mut item = node(role, &format!("row {i}"));
        item.enabled = v & 8 != 0;
        item.first_read = v & 16 != 0;
        item.offscreen = v & 32 != 0;
        item.id = Some(i.to_string());
        item.rect = [i64::from(v >> 6 & 15) * 8, i64::from(v >> 10 & 7) * 8, 12, 10];
        match i % 19 {
            0 => item.rect[0] = 400,
            1 => item.rect[2] = 0,
            2 => item.rect[1] = -5,
            3 => item.children.push(node("button", &format!("child {i}"))),
            _ => {}
        }
        outer.children.push(item);
    }
    vec![outer]
}

fn main() {
    let mut cases = 0;
    let mut emit = |roots: &[AxNode]| {
        let (table, cut) = element_table(roots, APP, [400, 300]);
        let gate = gate_table(roots, APP, [400, 300], &table);
        assert!(table.len() <= MAX_ELEMENTS && gate.len() <= MAX_ELEMENTS);
        assert!(table.iter().enumerate().all(|(i, row)| row.n == Some(i as u32 + 1)));
        assert!(gate.iter().all(|row| row.n.is_none()));
        let line = serde_json::to_string(&(cases, cut, table, gate)).unwrap();
        assert!(!line.contains("HIDDEN_MARKER"));
        println!("{line}");
        cases += 1;
    };
    for size in [0, 1, 149, 150, 151, 450, 3000] {
        // Equal keys straddle the cap. A unique title exposes any change in tie order.
        let mut nodes: Vec<_> = (0..size).map(|i| node("button", &format!("tie {i}"))).collect();
        emit(&nodes);
        for item in &mut nodes {
            item.offscreen = true;
        }
        emit(&nodes);
    }
    for seed in 0..256 {
        emit(&mixed(seed, [0, 16, 149, 150, 151, 300, 450, 1200][seed as usize % 8]));
    }
    eprintln!("{cases} synthetic trees checked");
}
