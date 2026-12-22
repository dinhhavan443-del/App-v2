//
//  RootView.swift
//  PEDINHIOS AIMLOCK
//
//  Khung chính: nền neon + menu trượt bên trái + các màn hình.
//

import SwiftUI
import Combine

struct RootView: View {

    @EnvironmentObject private var engine: AimEngine
    @State private var section: AppSection = .dashboard
    @State private var menuOpen = false
    @State private var showInfo = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            NeonBackground()

            content
                .disabled(menuOpen)
                .opacity(menuOpen ? 0.55 : 1)

            if menuOpen {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture { toggleMenu(false) }
                    .transition(.opacity)
            }

            DrawerMenu(selection: $section, isOpen: $menuOpen)
                .offset(x: menuOpen ? 0 : -300)
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: menuOpen)
        }
        .animation(.easeInOut(duration: 0.2), value: menuOpen)
        .onReceive(NotificationCenter.default.publisher(for: .pedinhiosOpenIPALab)) { _ in
            section = .lab
            menuOpen = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .pedinhiosOpenAutoKernel)) { _ in
            section = .autoKernel
            menuOpen = false
        }
        .sheet(isPresented: $showInfo) {
            InfoSheet()
                .environmentObject(engine)
                .environmentObject(PowerGuard.shared)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .dashboard:
            DashboardView(onMenu: { toggleMenu(true) }, onInfo: { showInfo = true })
        case .aim:
            AimView(onMenu: { toggleMenu(true) })
        case .visual:
            VisualView(onMenu: { toggleMenu(true) })
        case .patch:
            PatchView(onMenu: { toggleMenu(true) })
        case .files:
            FilesView(onMenu: { toggleMenu(true) })
        case .browser:
            BrowserView(onMenu: { toggleMenu(true) })
        case .scout:
            ScoutView(onMenu: { toggleMenu(true) })
        case .lab:
            LabView(onMenu: { toggleMenu(true) })
        case .kernel:
            KernelView(onMenu: { toggleMenu(true) })
                .environmentObject(OffsetCore.shared)
        case .matrix:
            MatrixView(onMenu: { toggleMenu(true) },
                       onGo: { section = $0; menuOpen = false })
                .environmentObject(OffsetCore.shared)
        case .autoKernel:
            AutoKernelView(onMenu: { toggleMenu(true) })
        case .fl0rk:
            Fl0rkView(onMenu: { toggleMenu(true) })
        case .fl0rkESP:
            Fl0rkESPView(onMenu: { toggleMenu(true) })
        case .fl0rkDNS:
            Fl0rkDNSView(onMenu: { toggleMenu(true) })
        case .fl0rkLog:
            Fl0rkLogView(onMenu: { toggleMenu(true) })
        case .system:
            SystemView(onMenu: { toggleMenu(true) })
        case .guide:
            GuideView(onMenu: { toggleMenu(true) })
        }
    }

    private func toggleMenu(_ open: Bool) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            menuOpen = open
        }
    }
}
