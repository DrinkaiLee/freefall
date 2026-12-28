// Counts requests of the title length, including unrelated requests of that size.
use freefall_client_core::privacy::{AxNode, TargetBinding, element_table};
use std::{
    alloc::{GlobalAlloc, Layout, System},
    sync::atomic::{AtomicUsize, Ordering::Relaxed},
};
static COPIES: AtomicUsize = AtomicUsize::new(0);
struct Count;
#[global_allocator]
static ALLOC: Count = Count;
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if layout.size() == 132 {
            COPIES.fetch_add(1, Relaxed);
        }
        // Forward the unmodified layout to the system allocator.
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        unsafe { System.dealloc(p, layout) }
    }
}
fn main() {
    let app = TargetBinding { pid: 42, start_time: 1 };
    let title = "A".repeat(132);
    let button = AxNode {
        role: "button".into(),
        owner: Some(app),
        enabled: true,
        rect: [0, 0, 10, 10],
        ..Default::default()
    };
    let mut root = AxNode {
        role: "group".into(),
        owner: Some(app),
        title: Some(title.clone()),
        dialog: true,
        rect: [0, 0, 800, 600],
        ..Default::default()
    };
    let mut counts = vec![];
    for n in [150, 2999] {
        root.children.resize(n, button.clone());
        COPIES.store(0, Relaxed);
        let (rows, cut) = element_table(std::slice::from_ref(&root), app, [800, 600]);
        let count = COPIES.load(Relaxed);
        assert_eq!((rows.len(), cut), (150, n > 150));
        assert!(rows.iter().all(|row| row.dialog.as_ref() == Some(&title)));
        println!("{n} candidates, {} rows, {count} allocations of 132 bytes", rows.len());
        counts.push(count);
    }
    if counts[0] != counts[1] {
        println!("FAIL: 132-byte allocation count changed as more controls were discarded");
        std::process::exit(1);
    }
    println!("PASS: 132-byte allocation count stayed constant");
}
