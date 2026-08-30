(() => {
  "use strict";

  const DATA_URLS = Object.freeze({
    itinerary: "data/itinerary.json",
    pois: "data/poi-cache.json",
    routes: "data/route-cache.json",
    routeGeometry: "data/route-geometry.json",
  });
  const EMBEDDED_DATA_KEY = "ROADBOOK_EMBEDDED_DATA";

  const ROUTE_GEOMETRY_SCHEMA_VERSION = 1;
  const GEOMETRY_CACHE_VERSION = 1;
  const GEOMETRY_CACHE_PREFIX = `roadbook:geometry:v${GEOMETRY_CACHE_VERSION}:`;
  const DRIVING_POLICY_NAME = "LEAST_TIME";
  const ROUTE_GEOMETRY_SOURCE = Object.freeze({
    provider: "AMap",
    api: "JS API 2.0",
    service: "AMap.Driving",
    extractedFrom: "routes[0].steps[].path",
  });
  const MAX_CONCURRENT_ROUTES = 2;
  const MIN_ROUTE_START_INTERVAL_MS = 850;
  const ROUTE_STATUS_COMPLETE_HIDE_DELAY_MS = 1500;
  const DAY_COLORS = ["#16A085", "#E67E22", "#2980B9", "#8E44AD", "#D35400"];

  const DRIVING_ROUTE_VISUAL = Object.freeze({
    outlineColor: "#fffdf8",
    overview: Object.freeze({
      normal: Object.freeze({
        strokeWeight: 3,
        strokeOpacity: 0.52,
        borderWeight: 1,
        zIndex: 72,
      }),
      conditional: Object.freeze({
        strokeWeight: 3,
        strokeOpacity: 0.34,
        borderWeight: 1,
        zIndex: 70,
      }),
    }),
    selected: Object.freeze({
      normal: Object.freeze({
        strokeWeight: 7,
        strokeOpacity: 0.96,
        borderWeight: 2,
        zIndex: 92,
      }),
      conditional: Object.freeze({
        strokeWeight: 7,
        strokeOpacity: 0.78,
        borderWeight: 2,
        zIndex: 88,
      }),
    }),
  });

  const OVERVIEW_MARKER_MIN_ZOOM = Object.freeze({
    airport: 4,
    sight: 5,
    hotel: 6,
    station: 7,
    service: 8,
    parking: 8,
    stop: 8,
  });

  const MARKER_Z_INDEX = Object.freeze({
    overview: Object.freeze({
      stop: 110,
      service: 110,
      parking: 110,
      sight: 120,
      airport: 125,
      station: 128,
      hotel: 130,
    }),
    active: Object.freeze({
      stop: 160,
      service: 160,
      parking: 160,
      sight: 170,
      airport: 175,
      station: 178,
      hotel: 180,
    }),
    highlighted: 300,
  });

  // Marker SVG paths: Lucide Icons, Copyright (c) 2026 Lucide Icons and Contributors, ISC License.
  const MARKER_META = Object.freeze({
    hotel: Object.freeze({
      chipIcon: "宿",
      label: "住宿",
      color: "#b8792f",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M2 20v-8a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v8"/><path d="M4 10V6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v4"/><path d="M12 4v6"/><path d="M2 18h20"/></svg>`,
    }),
    airport: Object.freeze({
      chipIcon: "✈",
      label: "机场",
      color: "#466f8b",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M17.8 19.2 16 11l3.5-3.5C21 6 21.5 4 21 3c-1-.5-3 0-4.5 1.5L13 8 4.8 6.2c-.5-.1-.9.1-1.1.5l-.3.5c-.2.5-.1 1 .3 1.3L9 12l-2 3H4l-1 1 3 2 2 3 1-1v-3l3-2 3.5 5.3c.3.4.8.5 1.3.3l.5-.2c.4-.3.6-.7.5-1.2z"/></svg>`,
    }),
    station: Object.freeze({
      chipIcon: "轨",
      label: "车站",
      color: "#746792",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M8 3.1V7a4 4 0 0 0 8 0V3.1"/><path d="m9 15-1-1"/><path d="m15 15 1-1"/><path d="M9 19c-2.8 0-5-2.2-5-5v-4a8 8 0 0 1 16 0v4c0 2.8-2.2 5-5 5Z"/><path d="m8 19-2 3"/><path d="m16 19 2 3"/></svg>`,
    }),
    sight: Object.freeze({
      chipIcon: "景",
      label: "游览地点",
      color: "#2b6a54",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m8 3 4 8 5-5 5 15H2L8 3z"/><path d="M4.14 15.08c2.62-1.57 5.24-1.43 7.86.42 2.74 1.94 5.49 2 8.23.19"/></svg>`,
    }),
    service: Object.freeze({
      chipIcon: "i",
      label: "游客服务",
      color: "#64736d",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><circle cx="12" cy="12" r="10"/><path d="M12 16v-4"/><path d="M12 8h.01"/></svg>`,
    }),
    parking: Object.freeze({
      chipIcon: "P",
      label: "停车地点",
      color: "#64736d",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 17V7h4a3 3 0 0 1 0 6H9"/></svg>`,
    }),
    stop: Object.freeze({
      chipIcon: "·",
      label: "停留地点",
      color: "#64736d",
      markerSvg: `<svg class="marker-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 13v8"/><path d="M12 3v3"/><path d="M18.172 6a2 2 0 0 1 1.414.586l2.06 2.06a1.207 1.207 0 0 1 0 1.708l-2.06 2.06a2 2 0 0 1-1.414.586H4a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1z"/></svg>`,
    }),
  });

  const MAP_STYLE_META = Object.freeze({
    normal: { label: "标准", uri: "amap://styles/normal" },
    fresh: { label: "草色青", uri: "amap://styles/fresh" },
    macaron: { label: "马卡龙", uri: "amap://styles/macaron" },
  });

  const MODE_META = Object.freeze({
    driving: { label: "自驾", icon: "↗" },
    walking: { label: "步行", icon: "步" },
    flight: { label: "航班", icon: "✈" },
    rail: { label: "轨道交通", icon: "轨" },
    scenic: { label: "景区交通", icon: "接" },
  });

  const ROUTE_STATE_LABELS = Object.freeze({
    pending: "待加载",
    queued: "待加载",
    loading: "加载中",
    cached: "已缓存",
    loaded: "已完成",
    failed: "加载失败",
  });

  const UI_STORAGE_KEYS = Object.freeze({
    sidebarWidth: "roadbook:ui:sidebar-width:v1",
    textSize: "roadbook:ui:text-size:v1",
    desktopView: "roadbook:ui:desktop-view:v1",
    mobileView: "roadbook:ui:mobile-view:v1",
    mapStyle: "roadbook:ui:map-style:v1",
  });
  const BRANCH_STORAGE_PREFIX = "roadbook:selection:branches:v1";
  const VIEW_MODES = new Set(["split", "roadbook", "map"]);
  const TEXT_SIZE_META = Object.freeze({
    small: { label: "小", scale: 0.9 },
    normal: { label: "标准", scale: 1 },
    large: { label: "大", scale: 1.15 },
    xlarge: { label: "特大", scale: 1.3 },
  });
  const MOBILE_LAYOUT_QUERY = [
    "(max-width: 720px)",
    "(pointer: coarse) and (orientation: landscape) and (max-width: 950px)",
    "(orientation: landscape) and (max-height: 500px) and (max-width: 950px)",
  ].join(", ");
  const mobileLayoutMedia = window.matchMedia(MOBILE_LAYOUT_QUERY);
  const initialUiPreferences = loadUiPreferences();

  const dom = {
    skipLink: document.querySelector(".skip-link"),
    appToolbar: document.querySelector(".app-toolbar"),
    appShell: document.getElementById("app-shell"),
    roadbookPanel: document.querySelector(".roadbook-panel"),
    mapPanel: document.getElementById("map-panel"),
    panelResizer: document.getElementById("panel-resizer"),
    desktopViewButtons: [...document.querySelectorAll("button[data-desktop-view]")],
    mobileViewButtons: [...document.querySelectorAll("button[data-mobile-view]")],
    textSizeButtons: [...document.querySelectorAll("button[data-text-size]")],
    mobileControls: document.querySelector(".mobile-controls"),
    mobileControlsButton: document.getElementById("mobile-controls-button"),
    mobileControlsMenu: document.getElementById("mobile-controls-menu"),
    fontSizeControl: document.querySelector(".font-size-control"),
    fontSizeButton: document.getElementById("font-size-button"),
    fontSizeCurrent: document.getElementById("font-size-current"),
    fontSizeMenu: document.getElementById("font-size-menu"),
    fontSizeReset: document.getElementById("font-size-reset"),
    tripKicker: document.getElementById("trip-kicker"),
    tripTitle: document.getElementById("trip-title"),
    tripDates: document.getElementById("trip-dates"),
    tripStats: document.getElementById("trip-stats"),
    dayNavContainer: document.querySelector(".day-nav"),
    dayNav: document.getElementById("day-nav"),
    content: document.getElementById("roadbook-content"),
    mapContext: document.getElementById("map-context"),
    mapStyleControl: document.querySelector(".map-style-control"),
    mapStyleButton: document.getElementById("map-style-button"),
    mapStyleCurrent: document.getElementById("map-style-current"),
    mapStyleMenu: document.getElementById("map-style-menu"),
    mapStyleButtons: [...document.querySelectorAll("button[data-map-style]")],
    fitViewButton: document.getElementById("fit-view-button"),
    routeStatusCard: document.getElementById("route-status-card"),
    routeStatusTitle: document.getElementById("route-status-title"),
    routeStatusDetail: document.getElementById("route-status-detail"),
    retryRoutesButton: document.getElementById("retry-routes-button"),
    mapMessage: document.getElementById("map-message"),
    mapMessageTitle: document.getElementById("map-message-title"),
    mapMessageDetail: document.getElementById("map-message-detail"),
  };

  const state = {
    itinerary: null,
    poiCache: null,
    routeCache: null,
    routeGeometryCache: null,
    dataSource: null,
    selectedDay: null,
    selectedBranchByDay: new Map(),
    branchStorageAvailable: true,
    coordinateRegistry: new Map(),
    poiRegistry: new Map(),
    routeRegistry: new Map(),
    routeUsageRegistry: new Map(),
    markerRegistry: new Map(),
    schematicRegistry: new Map(),
    queue: [],
    queueSequence: 0,
    activeRequests: 0,
    drivingRequestCount: 0,
    nextRouteStartAt: 0,
    queueTimer: null,
    drivingPluginPromise: null,
    AMap: null,
    map: null,
    mapControls: {
      scale: null,
      scaleAttached: false,
      toolBar: null,
      toolBarAttached: false,
    },
    infoWindow: null,
    highlightedPoiKey: null,
    storageAvailable: false,
    mapReady: false,
    dataReady: false,
    staticGeometryWarnings: new Set(),
    mapLayoutFrame: null,
    mapLayoutTimer: null,
    mapResizeObserver: null,
    sidebarResizeFrame: null,
    pendingSidebarWidth: null,
    viewportFrame: null,
    dayNavOverflowFrame: null,
    dayNavCanScrollLeft: false,
    dayNavCanScrollRight: false,
    routeStatusHideTimer: null,
    routeStatusSequence: 0,
    routeStatusState: "preparing",
    routeStatusVisible: true,
    mobileControlsOpen: false,
    uiStorageAvailable: initialUiPreferences.storageAvailable,
    ui: {
      desktopView: initialUiPreferences.desktopView,
      mobileView: initialUiPreferences.mobileView,
      sidebarWidth: initialUiPreferences.sidebarWidth,
      textSize: initialUiPreferences.textSize,
      mapStyle: initialUiPreferences.mapStyle,
      resizing: false,
      isMobileLayout: mobileLayoutMedia.matches,
    },
  };

  document.addEventListener("DOMContentLoaded", bootstrap);

  async function bootstrap() {
    applyUiState({ notifyMap: false });
    bindStaticEvents();
    bindLayoutControls();

    try {
      const { itinerary, poiCache, routeCache, routeGeometryCache, source } = await loadRoadbookData();

      validateData(itinerary, poiCache, routeCache);
      state.itinerary = itinerary;
      state.poiCache = poiCache;
      state.routeCache = routeCache;
      state.routeGeometryCache = normalizeRouteGeometryCache(routeGeometryCache);
      state.dataSource = source;
      loadBranchSelections();
      dom.appShell.dataset.dataSource = source;
      dom.appShell.dataset.routeGeometryItemCount = String(
        Object.keys(state.routeGeometryCache.items).length,
      );
      state.storageAvailable = canUseLocalStorage();
      buildRegistries();
      renderAppChrome();
      renderSelectedContent();
      state.dataReady = true;
      exposeDeveloperApi();
      dom.appShell.setAttribute("aria-busy", "false");
    } catch (error) {
      console.error("[Roadbook] 行程数据读取失败", safeError(error));
      renderFatalDataError(error);
      showMapMessage(
        "行程数据未能读取",
        "请通过本项目的本地 HTTP 启动脚本打开页面，并确认 data 目录中的四份 JSON 文件完整。",
      );
      dom.appShell.setAttribute("aria-busy", "false");
      return;
    }

    try {
      await initializeMap();
      state.mapReady = true;
      dom.fitViewButton.disabled = false;
      createMarkers();
      createTransportSchematics();
      restoreGeometryCache();
      applyMapMode();
      fitCurrentView();
      enqueueAllRoutes();
      notifyMapLayoutChanged({ settle: true });
      exposeTestSnapshot();
    } catch (error) {
      console.error("[Roadbook] 高德地图初始化失败", safeError(error));
      showMapMessage(
        "高德地图暂不可用",
        mapErrorMessage(error),
      );
      updateRouteStatus();
      exposeTestSnapshot();
    }
  }

  async function loadRoadbookData() {
    if (window[EMBEDDED_DATA_KEY] !== undefined) {
      const embedded = window[EMBEDDED_DATA_KEY];
      if (!embedded || typeof embedded !== "object" || Array.isArray(embedded)) {
        throw new Error(`${EMBEDDED_DATA_KEY} 格式不正确`);
      }
      return {
        itinerary: embedded.itinerary,
        poiCache: embedded.poiCache,
        routeCache: embedded.routeCache,
        routeGeometryCache: embedded.routeGeometry,
        source: "embedded",
      };
    }

    const [itinerary, poiCache, routeCache, routeGeometryCache] = await Promise.all([
      fetchJson(DATA_URLS.itinerary),
      fetchJson(DATA_URLS.pois),
      fetchJson(DATA_URLS.routes),
      fetchRouteGeometryCache(),
    ]);
    return {
      itinerary,
      poiCache,
      routeCache,
      routeGeometryCache,
      source: "fetch",
    };
  }

  async function fetchJson(url) {
    const response = await fetch(url, { cache: "no-store" });
    if (!response.ok) {
      throw new Error(`${url} 返回 HTTP ${response.status}`);
    }
    return response.json();
  }

  async function fetchRouteGeometryCache() {
    try {
      return await fetchJson(DATA_URLS.routeGeometry);
    } catch (error) {
      console.warn("[Roadbook] 静态 route geometry 未能读取，将使用浏览器缓存或在线补齐", safeError(error));
      return createEmptyRouteGeometryCache();
    }
  }

  function normalizeRouteGeometryCache(cache) {
    if (
      !cache ||
      cache.schemaVersion !== ROUTE_GEOMETRY_SCHEMA_VERSION ||
      cache.geometryCacheVersion !== GEOMETRY_CACHE_VERSION ||
      cache.drivingPolicy !== DRIVING_POLICY_NAME ||
      !cache.items ||
      typeof cache.items !== "object" ||
      Array.isArray(cache.items)
    ) {
      console.warn("[Roadbook] 静态 route geometry schema 不兼容，将使用浏览器缓存或在线补齐");
      return createEmptyRouteGeometryCache();
    }
    return cache;
  }

  function createEmptyRouteGeometryCache() {
    return {
      schemaVersion: ROUTE_GEOMETRY_SCHEMA_VERSION,
      geometryCacheVersion: GEOMETRY_CACHE_VERSION,
      drivingPolicy: DRIVING_POLICY_NAME,
      items: {},
    };
  }

  function validateData(itinerary, poiCache, routeCache) {
    if (!itinerary || !Array.isArray(itinerary.days) || itinerary.days.length === 0) {
      throw new Error("itinerary.json 缺少 days 数据");
    }
    if (!poiCache || !poiCache.items || typeof poiCache.items !== "object") {
      throw new Error("poi-cache.json 缺少 items 数据");
    }
    if (!routeCache || !routeCache.items || typeof routeCache.items !== "object") {
      throw new Error("route-cache.json 缺少 items 数据");
    }
  }

  function buildRegistries() {
    for (const [key, poi] of Object.entries(state.poiCache.items)) {
      if (!poi || !poi.selected?.location) continue;
      const location = parseLocation(poi.selected.location);
      if (!location) continue;

      const normalized = {
        key,
        ...poi,
        location,
        displayName: poi.originalName || poi.selected.name || key,
        category: inferPoiCategory(poi),
        isProxy: Boolean(poi.resolution?.method?.includes("proxy")),
        markerDisplay: poi.markerDisplay ?? poi.mapDisplay ?? true,
        schematicEndpoint: poi.schematicEndpoint === true,
      };
      state.coordinateRegistry.set(key, normalized);
      if (normalized.markerDisplay) state.poiRegistry.set(key, normalized);
    }

    for (const [key, route] of Object.entries(state.routeCache.items)) {
      if (!route || route.mode !== "driving") continue;
      state.routeRegistry.set(key, {
        key,
        ...route,
        geometryState: "pending",
        geometryPath: null,
        geometrySource: null,
        geometryCapturedAt: null,
        overlay: null,
        visualVisible: false,
        directionVisible: false,
        visualStyle: null,
        queued: false,
        priority: 0,
        attempt: 0,
        lastError: null,
      });
    }

    for (const day of state.itinerary.days) {
      for (const segment of day.transportSegments || []) {
        registerRouteUsage(day, null, segment);
      }
      for (const branch of day.branches || []) {
        for (const segment of branch.transportSegments || []) {
          registerRouteUsage(day, branch, segment);
        }
      }
    }
  }

  function registerRouteUsage(day, branch, segment) {
    if (segment?.mode !== "driving" || !segment.routeCacheKey) return;
    const branchActivationConditional = branch
      ? Boolean(branch.activationConditional ?? branch.executionConditional ?? false)
      : false;
    const usage = {
      routeKey: segment.routeCacheKey,
      dayNumber: day.dayNumber,
      branchId: branch?.id || null,
      segmentId: segment.id || null,
      segmentExecutionConditional: Boolean(
        segment.executionConditional ?? segment.conditional ?? false,
      ),
      branchActivationConditional,
      displayRole: segment.displayRole || "primary",
      branchDisplayRole: branch?.displayRole || "primary",
      isDefaultBranch: branch ? branch.id === day.defaultBranchId : true,
    };

    if (!state.routeUsageRegistry.has(usage.routeKey)) {
      state.routeUsageRegistry.set(usage.routeKey, []);
    }
    state.routeUsageRegistry.get(usage.routeKey).push(usage);
  }

  function renderAppChrome() {
    const trip = state.itinerary.trip;
    const primaryEstimate = getPrimaryTripEstimate(trip);
    const hasBranches = state.itinerary.days.some((day) => day.branches?.length);
    const title = trip.shortTitle || trip.title || "旅行 Roadbook";
    dom.tripKicker.textContent = trip.kicker || "TRAVEL · ROADBOOK";
    dom.tripTitle.textContent = title;
    dom.tripTitle.title = trip.title || "";
    dom.tripDates.textContent = `${formatDate(trip.dateRange?.start)} — ${formatDate(trip.dateRange?.end)} · ${trip.dayCount} 天 ${trip.nightCount} 晚`;
    const stats = [renderTripStat("行程", `${trip.dayCount}天${trip.nightCount}晚`)];
    if (primaryEstimate) {
      const estimateLabel = primaryEstimate.label || (hasBranches ? "主方案" : "计划");
      stats.push(renderTripStat(`${estimateLabel}里程`, primaryEstimate.distanceText || formatDistance(primaryEstimate.distanceMeters)));
      stats.push(renderTripStat(`${estimateLabel}纯驾驶`, primaryEstimate.pureDrivingTimeText || formatDuration(primaryEstimate.durationSeconds)));
    }
    dom.tripStats.style.setProperty("--trip-stat-count", String(stats.length));
    dom.tripStats.dataset.statCount = String(stats.length);
    dom.tripStats.innerHTML = stats.join("");
    applyDocumentMetadata(trip);

    const navButtons = [
      `<button class="day-nav-button overview" type="button" data-day="overview" aria-current="page">全览</button>`,
      ...state.itinerary.days.map(
        (day) =>
          `<button class="day-nav-button" type="button" data-day="${day.dayNumber}" title="${escapeHtml(day.title)}">D${day.dayNumber}</button>`,
      ),
    ];
    dom.dayNav.innerHTML = navButtons.join("");
    scheduleDayNavOverflowHints();
    updateMapContext();
  }

  function getPrimaryTripEstimate(trip) {
    const overall = trip?.overallSelfDriveEstimate;
    if (!overall) return null;
    const estimate = overall.primary || overall.default || overall.main || overall.branchA || overall;
    return Number.isFinite(Number(estimate?.distanceMeters)) || estimate?.distanceText
      ? estimate
      : null;
  }

  function applyDocumentMetadata(trip) {
    const shortTitle = trip.shortTitle || trip.title || "旅行";
    const pageTitle = trip.browserTitle || `${shortTitle} Roadbook`;
    const description = trip.description || `${shortTitle}：每日行程、真实高德 POI 与驾车道路。`;
    document.title = pageTitle;
    const values = {
      'meta[name="description"]': description,
      'meta[property="og:title"]': pageTitle,
      'meta[property="og:description"]': description,
      'meta[name="twitter:title"]': pageTitle,
      'meta[name="twitter:description"]': description,
    };
    for (const [selector, content] of Object.entries(values)) {
      document.querySelector(selector)?.setAttribute("content", content);
    }
  }

  function renderTripStat(label, value) {
    return `<div class="trip-stat"><span>${escapeHtml(label)}</span><strong>${escapeHtml(value)}</strong></div>`;
  }

  function renderSelectedContent() {
    if (!state.itinerary) return;
    dom.content.innerHTML = state.selectedDay
      ? renderDayDetail(findDay(state.selectedDay))
      : renderOverview();
    updateRouteStateElements();
  }

  function renderOverview() {
    const trip = state.itinerary.trip;
    const warnings = activeWarnings(state.itinerary.warnings);
    const routeWarning = warnings.find((warning) => warning.displayInOverview === true)
      || warnings.find((warning) => warning.requiresUserConfirmation === true)
      || warnings.find((warning) => /RECHECK|OPERATION|WEATHER|CLOSURE/i.test(warning.code || ""));
    const overviewTitle = trip.overviewTitle || trip.shortTitle || trip.title || "旅程全览";

    return `
      <section class="overview-intro">
        <span class="section-kicker">TRIP AT A GLANCE</span>
        <h2>${escapeHtml(overviewTitle)}</h2>
        <p>${escapeHtml((trip.routeOverview || []).join(" · "))}</p>
        ${routeWarning ? `<p style="margin-top:9px;color:#e9c895">行前提醒：${escapeHtml(routeWarning.message)}</p>` : ""}
      </section>
      <div class="overview-list">
        ${state.itinerary.days.map(renderOverviewDayCard).join("")}
      </div>
    `;
  }

  function renderOverviewDayCard(day) {
    const color = dayColor(day.dayNumber);
    const pois = getDayPois(day).slice(0, 4);
    const remaining = Math.max(0, getDayPois(day).length - pois.length);
    return `
      <article class="day-card overview-card" style="--day-color:${color}">
        <button class="overview-open" type="button" data-day="${day.dayNumber}" aria-label="查看 D${day.dayNumber} ${escapeHtml(day.title)}">
          <span class="day-number">D${day.dayNumber}</span>
          <span class="day-heading-copy">
            <span class="day-date">${escapeHtml(formatDayDate(day))}</span>
            <span class="overview-title">${escapeHtml(day.title)}</span>
          </span>
          <span class="overview-arrow" aria-hidden="true">→</span>
        </button>
        <p class="day-route-summary">${escapeHtml(day.routeSummary)}</p>
        ${renderMetrics(day.selfDriveEstimate)}
        <div class="place-list" style="margin-top:14px">
          ${pois.map(renderPlaceButton).join("")}
          ${remaining ? `<span class="more-places">+${remaining} 个地点</span>` : ""}
        </div>
      </article>
    `;
  }

  function renderDayDetail(day) {
    if (!day) return "";
    const context = getDayDisplayContext(day);
    const color = dayColor(day.dayNumber);
    const dayPois = context.poiKeys.map((key) => state.poiRegistry.get(key)).filter(Boolean);
    const segments = context.transportSegments;

    return `
      <article class="day-card day-detail" style="--day-color:${color}">
        <header class="day-card-heading">
          <span class="day-number">D${day.dayNumber}</span>
          <div class="day-heading-copy">
            <span class="day-date">${escapeHtml(formatDayDate(day))}</span>
            <h2>${escapeHtml(day.title)}</h2>
          </div>
        </header>

        ${context.branch ? renderBranchSelector(context) : ""}
        <p class="day-route-summary">${escapeHtml(context.routeSummary)}</p>
        ${renderMetrics(context.selfDriveEstimate)}

        <section class="card-section">
          <div class="section-heading"><h3>当天地图地点</h3><span>${dayPois.length} 个已定位地点</span></div>
          <div class="place-list">${dayPois.map(renderPlaceButton).join("")}</div>
        </section>

        ${segments.length ? renderTransportSection(segments) : ""}
        ${context.schedule.length ? renderScheduleSection("时间安排", context.schedule) : ""}
        ${day.branches?.length && !context.branch ? renderBranches(day.branches) : ""}
        ${day.conditions?.length ? renderConditions(day.conditions) : ""}
        ${renderAccommodation(day.accommodation)}
        ${day.focus?.length ? renderFocus(day.focus) : ""}
        ${activeWarnings(day.warnings).length ? renderWarnings(day.warnings) : ""}
      </article>
    `;
  }

  function renderBranchSelector(context) {
    const branch = context.branch;
    const titleId = `branch-selector-title-d${context.day.dayNumber}`;
    const activeCode = branch.shortLabel || branch.id.split("-").pop() || branch.id;
    return `
      <section class="branch-selector" aria-labelledby="${titleId}">
        <div class="branch-selector-heading">
          <span id="${titleId}">行程方案</span>
          <strong>当前 · 方案 ${escapeHtml(activeCode)}</strong>
        </div>
        <div class="branch-selector-options" role="group" aria-label="D${context.day.dayNumber} 行程方案">
          ${context.day.branches
            .map((candidate, index) => {
              const code = candidate.shortLabel || candidate.id.split("-").pop() || String(index + 1);
              const label = candidate.label || candidate.condition || candidate.id;
              return `
                <button
                  class="branch-selector-button"
                  type="button"
                  data-branch-day="${context.day.dayNumber}"
                  data-branch-id="${escapeHtml(candidate.id)}"
                  aria-pressed="${candidate.id === branch.id}"
                >
                  <span class="branch-selector-code">${escapeHtml(code)}</span>
                  <span>${escapeHtml(label)}</span>
                </button>
              `;
            })
            .join("")}
        </div>
        <p class="branch-selector-condition"><span>当前条件：</span>${escapeHtml(branch.condition || "按当天实际情况执行")}</p>
      </section>
    `;
  }

  function renderMetrics(estimate) {
    if (!estimate) return "";
    return `
      <div class="metric-row">
        <div class="metric">
          <span>计划自驾里程</span>
          <strong>${escapeHtml(estimate.distanceText || formatDistance(estimate.distanceMeters))}</strong>
        </div>
        <div class="metric">
          <span>计划纯驾驶</span>
          <strong>${escapeHtml(estimate.pureDrivingTimeText || formatDuration(estimate.durationSeconds))}</strong>
        </div>
      </div>
    `;
  }

  function renderPlaceButton(poi) {
    const meta = markerMeta(poi.category);
    const showProxyMark = poi.isProxy && poi.resolution?.showProxyNotice === true;
    return `
      <button class="place-button${showProxyMark ? " proxy" : ""}" style="--marker-color:${meta.color}" type="button" data-poi-key="${escapeHtml(poi.key)}" title="在地图上查看 ${escapeHtml(poi.displayName)}">
        <span class="place-symbol" aria-hidden="true">${meta.chipIcon}</span>
        <span>${escapeHtml(poi.displayName)}</span>
      </button>
    `;
  }

  function renderTransportSection(segments) {
    const visibleSegments = uniqueBy(
      segments.filter((segment) => segment.fromPoiKey || segment.toPoiKey),
      (segment) => segment.routeCacheKey || segment.id,
    );
    if (!visibleSegments.length) return "";

    return `
      <section class="card-section">
        <div class="section-heading"><h3>交通与道路</h3><span>按原行程交通方式区分</span></div>
        <div class="route-segment-list">
          ${visibleSegments.map(renderTransportSegment).join("")}
        </div>
      </section>
    `;
  }

  function renderTransportSegment(segment) {
    const mode = MODE_META[segment.mode] || { label: segment.mode, icon: "·" };
    const from = poiName(segment.fromPoiKey);
    const to = poiName(segment.toPoiKey);
    const route = segment.routeCacheKey ? state.routeRegistry.get(segment.routeCacheKey) : null;
    const stats = route?.result
      ? `${formatDistance(route.result.distanceMeters)} · ${formatDuration(route.result.durationSeconds)}`
      : segment.condition || segment.sourceText || (segment.mode === "driving" ? "道路数据待加载" : "示意连接，不按驾车规划");
    const routeState = route
      ? `<span class="route-state" data-route-state data-route-key="${escapeHtml(route.key)}" data-state="${route.geometryState}">自驾</span>`
      : `<span class="route-state">${escapeHtml(mode.label)}</span>`;

    return `
      <div class="route-segment">
        <span class="route-mode-icon" aria-hidden="true">${mode.icon}</span>
        <span class="route-segment-copy">
          <strong>${escapeHtml(from)} → ${escapeHtml(to)}</strong>
          <span>${escapeHtml(stats)}</span>
        </span>
        ${routeState}
      </div>
    `;
  }

  function renderScheduleSection(title, schedule) {
    return `
      <section class="card-section">
        <div class="section-heading"><h3>${escapeHtml(title)}</h3><span>${schedule.length} 项</span></div>
        ${renderSchedule(schedule)}
      </section>
    `;
  }

  function renderSchedule(schedule) {
    return `
      <ol class="schedule-list">
        ${schedule
          .map((item) => {
            const pois = (item.poiKeys || []).map((key) => state.poiRegistry.get(key)).filter(Boolean);
            const mode = item.transportMode ? MODE_META[item.transportMode] : null;
            return `
              <li class="schedule-item">
                <time class="schedule-time">${escapeHtml(item.time || "待定")}</time>
                <span class="schedule-axis" aria-hidden="true"><span class="schedule-dot"></span></span>
                <div class="schedule-copy">
                  ${escapeHtml(item.activity || "")}
                  ${mode ? `<span class="mode-badge ${escapeHtml(item.transportMode)}">${mode.icon} ${escapeHtml(mode.label)}</span>` : ""}
                  ${item.condition ? `<span class="certainty-badge">条件：${escapeHtml(item.condition)}</span>` : ""}
                  ${pois.length ? `<div class="schedule-place-row">${pois.map(renderPlaceButton).join("")}</div>` : ""}
                </div>
              </li>
            `;
          })
          .join("")}
      </ol>
    `;
  }

  function renderBranches(branches) {
    return `
      <section class="card-section">
        <div class="section-heading"><h3>条件分支</h3><span>按当天实际情况选择</span></div>
        ${branches
          .map(
            (branch, index) => `
              <section class="branch-card">
                <span class="branch-label">方案 ${String.fromCharCode(65 + index)}</span>
                <h3>${escapeHtml(branch.condition || branch.id)}</h3>
                <p class="branch-route">${escapeHtml(branch.routeSummary || "")}</p>
                ${renderMetrics(branch.selfDriveEstimate)}
                ${branch.schedule?.length ? renderSchedule(branch.schedule) : ""}
              </section>
            `,
          )
          .join("")}
      </section>
    `;
  }

  function renderConditions(conditions) {
    const normalized = conditions.map((condition) =>
      typeof condition === "string"
        ? condition
        : condition.text || condition.condition || condition.message || JSON.stringify(condition),
    );
    return `
      <section class="card-section">
        <div class="warning-box">
          <h3><span aria-hidden="true">◇</span>执行前置条件</h3>
          <ul class="warning-list">${normalized.map((text) => `<li>${escapeHtml(text)}</li>`).join("")}</ul>
        </div>
      </section>
    `;
  }

  function renderAccommodation(accommodation) {
    if (!accommodation || !accommodation.originalName) return "";
    const breakfast = accommodation.breakfast === "included" ? "含早餐" : accommodation.breakfast === "not_included" ? "不含早餐" : "早餐以预订为准";
    return `
      <section class="card-section">
        <div class="section-heading"><h3>今晚住宿</h3></div>
        <button class="accommodation-card place-button" type="button" data-poi-key="${escapeHtml(accommodation.poiKey || "")}">
          <span class="accommodation-icon" aria-hidden="true">宿</span>
          <span><strong>${escapeHtml(accommodation.originalName)}</strong><span>${escapeHtml(breakfast)}</span></span>
        </button>
      </section>
    `;
  }

  function renderFocus(focus) {
    return `
      <section class="card-section">
        <div class="section-heading"><h3>当天重点</h3></div>
        <ul class="focus-list">${focus.map((item) => `<li>${escapeHtml(item)}</li>`).join("")}</ul>
      </section>
    `;
  }

  function renderWarnings(warnings) {
    const visibleWarnings = activeWarnings(warnings);
    if (!visibleWarnings.length) return "";
    return `
      <section class="card-section">
        <div class="warning-box">
          <h3><span aria-hidden="true">!</span>行前留意</h3>
          <ul class="warning-list">${visibleWarnings.map((warning) => `<li>${escapeHtml(warning.message || warning)}</li>`).join("")}</ul>
        </div>
      </section>
    `;
  }

  function renderFatalDataError(error) {
    dom.content.innerHTML = `
      <div class="fatal-card" role="alert">
        <span class="map-message-icon" aria-hidden="true">!</span>
        <div>
          <strong>行程数据读取失败</strong>
          <span>${escapeHtml(safeError(error))}</span>
        </div>
      </div>
    `;
  }

  function bindStaticEvents() {
    dom.dayNav.addEventListener("click", (event) => {
      const button = event.target.closest("[data-day]");
      if (!button) return;
      selectDay(button.dataset.day);
    });

    dom.dayNav.addEventListener("scroll", scheduleDayNavOverflowHints, { passive: true });

    dom.content.addEventListener("click", (event) => {
      const branchButton = event.target.closest("[data-branch-id]");
      if (branchButton) {
        setDayBranch(
          Number(branchButton.dataset.branchDay || state.selectedDay),
          branchButton.dataset.branchId,
          { restoreFocus: true },
        );
        return;
      }
      const dayButton = event.target.closest("[data-day]");
      if (dayButton) {
        selectDay(dayButton.dataset.day);
        return;
      }
      const poiButton = event.target.closest("[data-poi-key]");
      if (poiButton?.dataset.poiKey) {
        focusPoi(poiButton.dataset.poiKey);
      }
    });

    dom.fitViewButton.addEventListener("click", fitCurrentView);
    dom.retryRoutesButton.addEventListener("click", retryRelevantFailedRoutes);
    dom.mapStyleButton.addEventListener("click", () => {
      if (dom.mapStyleMenu.hidden) openMapStyleMenu();
      else closeMapStyleMenu({ restoreFocus: true });
    });
    for (const button of dom.mapStyleButtons) {
      button.addEventListener("click", () => setMapStyle(button.dataset.mapStyle));
    }
  }

  function loadUiPreferences() {
    const fallback = {
      sidebarWidth: null,
      textSize: "normal",
      desktopView: "split",
      mobileView: "split",
      mapStyle: "macaron",
      storageAvailable: true,
    };

    try {
      const sidebarWidth = Number(window.localStorage.getItem(UI_STORAGE_KEYS.sidebarWidth));
      const textSize = window.localStorage.getItem(UI_STORAGE_KEYS.textSize);
      const desktopView = window.localStorage.getItem(UI_STORAGE_KEYS.desktopView);
      const mobileView = window.localStorage.getItem(UI_STORAGE_KEYS.mobileView);
      const mapStyle = window.localStorage.getItem(UI_STORAGE_KEYS.mapStyle);
      return {
        sidebarWidth: Number.isFinite(sidebarWidth) && sidebarWidth > 0 ? sidebarWidth : null,
        textSize: Object.hasOwn(TEXT_SIZE_META, textSize) ? textSize : fallback.textSize,
        desktopView: VIEW_MODES.has(desktopView) ? desktopView : fallback.desktopView,
        mobileView: VIEW_MODES.has(mobileView) ? mobileView : fallback.mobileView,
        mapStyle: Object.hasOwn(MAP_STYLE_META, mapStyle) ? mapStyle : fallback.mapStyle,
        storageAvailable: true,
      };
    } catch {
      return { ...fallback, storageAvailable: false };
    }
  }

  function saveUiPreference(name, value) {
    const key = UI_STORAGE_KEYS[name];
    if (!key) return;
    try {
      window.localStorage.setItem(key, String(value));
      state.uiStorageAvailable = true;
    } catch {
      state.uiStorageAvailable = false;
    }
  }

  function defaultSidebarWidth() {
    return Math.min(470, Math.max(390, window.innerWidth * 0.31));
  }

  function sidebarWidthBounds() {
    const shellWidth = dom.appShell?.getBoundingClientRect().width || window.innerWidth;
    const minimum = 340;
    const resizerWidth = 10;
    const minimumMapWidth = 340;
    const maximum = Math.max(minimum, Math.min(720, shellWidth - minimumMapWidth - resizerWidth));
    return { minimum, maximum };
  }

  function clampSidebarWidth(value) {
    const { minimum, maximum } = sidebarWidthBounds();
    const numeric = Number.isFinite(Number(value)) ? Number(value) : defaultSidebarWidth();
    return Math.round(Math.min(maximum, Math.max(minimum, numeric)));
  }

  function setSidebarWidth(value, options = {}) {
    const nextWidth = clampSidebarWidth(value);
    const { minimum, maximum } = sidebarWidthBounds();
    state.ui.sidebarWidth = nextWidth;
    dom.appShell.style.setProperty("--sidebar-width", `${nextWidth}px`);
    dom.panelResizer.setAttribute("aria-valuemin", String(Math.round(minimum)));
    dom.panelResizer.setAttribute("aria-valuemax", String(Math.round(maximum)));
    dom.panelResizer.setAttribute("aria-valuenow", String(nextWidth));
    dom.panelResizer.setAttribute("aria-valuetext", `Roadbook 宽度 ${nextWidth} 像素`);
    if (options.persist) saveUiPreference("sidebarWidth", nextWidth);
    if (options.persist && state.dataReady) updateTestSnapshotDataset();
    if (options.notifyMap) notifyMapLayoutChanged();
    return nextWidth;
  }

  function setPanelAccessibility(panel, visible) {
    panel.inert = !visible;
    panel.toggleAttribute("inert", !visible);
    if (visible) panel.removeAttribute("aria-hidden");
    else panel.setAttribute("aria-hidden", "true");
  }

  function applyUiState(options = {}) {
    const activeView = state.ui.isMobileLayout ? state.ui.mobileView : state.ui.desktopView;
    const roadbookVisible = activeView !== "map";
    const mapVisible = activeView !== "roadbook";

    dom.appShell.dataset.desktopView = state.ui.desktopView;
    dom.appShell.dataset.mobileView = state.ui.mobileView;
    dom.appShell.dataset.textSize = state.ui.textSize;
    dom.appShell.dataset.mobileLayout = String(state.ui.isMobileLayout);
    dom.appToolbar.dataset.mobileView = state.ui.mobileView;
    dom.appToolbar.dataset.mobileLayout = String(state.ui.isMobileLayout);
    dom.appShell.classList.toggle("is-resizing", state.ui.resizing);
    document.body.classList.toggle("is-resizing", state.ui.resizing);
    setSidebarWidth(state.ui.sidebarWidth, { persist: false, notifyMap: false });

    for (const button of dom.desktopViewButtons) {
      button.setAttribute("aria-pressed", String(button.dataset.desktopView === state.ui.desktopView));
    }
    for (const button of dom.mobileViewButtons) {
      button.setAttribute("aria-pressed", String(button.dataset.mobileView === state.ui.mobileView));
    }
    for (const button of dom.textSizeButtons) {
      button.setAttribute("aria-pressed", String(button.dataset.textSize === state.ui.textSize));
    }

    const textMeta = TEXT_SIZE_META[state.ui.textSize] || TEXT_SIZE_META.normal;
    dom.fontSizeCurrent.textContent = textMeta.label;
    dom.fontSizeButton.setAttribute("aria-label", `文字大小，当前${textMeta.label}`);
    applyMapStyleUi();
    setPanelAccessibility(dom.roadbookPanel, roadbookVisible);
    setPanelAccessibility(dom.mapPanel, mapVisible);
    dom.skipLink.hidden = !roadbookVisible;
    if (state.ui.isMobileLayout) closeFontSizeMenu();
    else closeMobileControls();

    scheduleDayNavOverflowHints();
    if (state.dataReady) updateTestSnapshotDataset();
    if (options.notifyMap !== false && mapVisible) notifyMapLayoutChanged({ settle: true });
  }

  function setDesktopView(view) {
    if (!VIEW_MODES.has(view) || state.ui.desktopView === view) return;
    state.ui.desktopView = view;
    saveUiPreference("desktopView", view);
    applyUiState();
  }

  function setMobileView(view) {
    if (!VIEW_MODES.has(view) || state.ui.mobileView === view) return;
    state.ui.mobileView = view;
    saveUiPreference("mobileView", view);
    applyUiState();
  }

  function setTextSize(textSize) {
    if (!Object.hasOwn(TEXT_SIZE_META, textSize)) return;
    const fontMenuWasOpen = !dom.fontSizeMenu.hidden;
    const mobileControlsWereOpen = state.mobileControlsOpen;
    state.ui.textSize = textSize;
    saveUiPreference("textSize", textSize);
    applyUiState({ notifyMap: false });
    closeFontSizeMenu({ restoreFocus: fontMenuWasOpen });
    closeMobileControls({ restoreFocus: mobileControlsWereOpen });
  }

  function applyMapStyleUi() {
    const meta = MAP_STYLE_META[state.ui.mapStyle] || MAP_STYLE_META.macaron;
    dom.mapStyleCurrent.textContent = meta.label;
    dom.mapStyleButton.setAttribute("aria-label", `地图样式，当前${meta.label}`);
    for (const button of dom.mapStyleButtons) {
      button.setAttribute("aria-pressed", String(button.dataset.mapStyle === state.ui.mapStyle));
    }
  }

  function setMapStyle(mapStyle) {
    if (!Object.hasOwn(MAP_STYLE_META, mapStyle)) mapStyle = "macaron";
    state.ui.mapStyle = mapStyle;
    saveUiPreference("mapStyle", mapStyle);
    applyMapStyleUi();
    closeMapStyleMenu({ restoreFocus: true });

    if (state.mapReady && state.map && typeof state.map.setMapStyle === "function") {
      try {
        state.map.setMapStyle(MAP_STYLE_META[mapStyle].uri);
      } catch (error) {
        console.warn("[Roadbook] 地图样式切换失败，偏好已保存", safeError(error));
      }
    }
    if (state.dataReady) updateTestSnapshotDataset();
  }

  function openMapStyleMenu() {
    closeFontSizeMenu();
    closeMobileControls();
    dom.mapStyleMenu.hidden = false;
    dom.mapStyleButton.setAttribute("aria-expanded", "true");
    const current = dom.mapStyleButtons.find((button) => button.dataset.mapStyle === state.ui.mapStyle);
    current?.focus();
  }

  function closeMapStyleMenu(options = {}) {
    if (dom.mapStyleMenu.hidden) return;
    dom.mapStyleMenu.hidden = true;
    dom.mapStyleButton.setAttribute("aria-expanded", "false");
    if (options.restoreFocus) dom.mapStyleButton.focus();
  }

  function openFontSizeMenu() {
    closeMapStyleMenu();
    closeMobileControls();
    dom.fontSizeMenu.hidden = false;
    dom.fontSizeButton.setAttribute("aria-expanded", "true");
    const current = dom.textSizeButtons.find((button) => button.dataset.textSize === state.ui.textSize);
    current?.focus();
  }

  function closeFontSizeMenu(options = {}) {
    if (dom.fontSizeMenu.hidden) return;
    dom.fontSizeMenu.hidden = true;
    dom.fontSizeButton.setAttribute("aria-expanded", "false");
    if (options.restoreFocus) dom.fontSizeButton.focus();
  }

  function loadBranchSelections() {
    state.selectedBranchByDay.clear();
    const storageKey = branchStorageKey();
    try {
      const stored = JSON.parse(window.localStorage.getItem(storageKey) || "{}");
      for (const day of state.itinerary.days) {
        if (!day.branches?.length) continue;
        const allowed = new Set(day.branches.map((branch) => branch.id));
        const storedId = stored?.[String(day.dayNumber)];
        const fallback = day.defaultBranchId || day.branches[0]?.id;
        state.selectedBranchByDay.set(
          day.dayNumber,
          allowed.has(storedId) ? storedId : allowed.has(fallback) ? fallback : day.branches[0].id,
        );
      }
      state.branchStorageAvailable = true;
    } catch {
      for (const day of state.itinerary.days) {
        if (day.branches?.length) {
          state.selectedBranchByDay.set(day.dayNumber, day.defaultBranchId || day.branches[0].id);
        }
      }
      state.branchStorageAvailable = false;
    }
  }

  function branchStorageKey() {
    const namespace = String(
      state.itinerary?.source?.fingerprint || state.itinerary?.trip?.id || "roadbook",
    ).slice(0, 24);
    return `${BRANCH_STORAGE_PREFIX}:${namespace}`;
  }

  function saveBranchSelection(dayNumber, branchId) {
    try {
      const selections = Object.fromEntries(
        [...state.selectedBranchByDay].map(([day, id]) => [String(day), id]),
      );
      window.localStorage.setItem(branchStorageKey(), JSON.stringify(selections));
      state.branchStorageAvailable = true;
    } catch {
      state.branchStorageAvailable = false;
    }
  }

  function openMobileControls() {
    if (!state.ui.isMobileLayout) return;
    closeMapStyleMenu();
    closeFontSizeMenu();
    state.mobileControlsOpen = true;
    dom.mobileControlsMenu.hidden = false;
    dom.mobileControlsButton.setAttribute("aria-expanded", "true");
    const current = dom.mobileControlsMenu.querySelector(
      `button[data-mobile-view="${state.ui.mobileView}"]`,
    );
    current?.focus();
    if (state.dataReady) updateTestSnapshotDataset();
  }

  function closeMobileControls(options = {}) {
    const wasOpen = state.mobileControlsOpen || !dom.mobileControlsMenu.hidden;
    state.mobileControlsOpen = false;
    dom.mobileControlsMenu.hidden = true;
    dom.mobileControlsButton.setAttribute("aria-expanded", "false");
    if (wasOpen && options.restoreFocus && state.ui.isMobileLayout) {
      dom.mobileControlsButton.focus();
    }
    if (wasOpen && state.dataReady) updateTestSnapshotDataset();
  }

  function toggleMobileControls() {
    if (state.mobileControlsOpen) closeMobileControls({ restoreFocus: true });
    else openMobileControls();
  }

  function bindLayoutControls() {
    for (const button of dom.desktopViewButtons) {
      button.addEventListener("click", () => setDesktopView(button.dataset.desktopView));
    }
    for (const button of dom.mobileViewButtons) {
      button.addEventListener("click", () => {
        setMobileView(button.dataset.mobileView);
        closeMobileControls({ restoreFocus: true });
      });
    }
    for (const button of dom.textSizeButtons) {
      button.addEventListener("click", () => setTextSize(button.dataset.textSize));
    }

    dom.fontSizeButton.addEventListener("click", () => {
      if (dom.fontSizeMenu.hidden) openFontSizeMenu();
      else closeFontSizeMenu({ restoreFocus: true });
    });
    dom.mobileControlsButton.addEventListener("click", toggleMobileControls);
    dom.fontSizeReset.addEventListener("click", () => setTextSize("normal"));
    document.addEventListener("pointerdown", (event) => {
      if (!dom.fontSizeControl.contains(event.target)) closeFontSizeMenu();
      if (!dom.mapStyleControl.contains(event.target)) closeMapStyleMenu();
      if (!dom.mobileControls.contains(event.target)) closeMobileControls();
    });
    document.addEventListener("keydown", (event) => {
      if (event.key !== "Escape") return;
      if (!dom.mapStyleMenu.hidden) {
        event.preventDefault();
        closeMapStyleMenu({ restoreFocus: true });
        return;
      }
      if (!dom.fontSizeMenu.hidden) {
        event.preventDefault();
        closeFontSizeMenu({ restoreFocus: true });
        return;
      }
      if (state.mobileControlsOpen) {
        event.preventDefault();
        closeMobileControls({ restoreFocus: true });
        return;
      }
      if (state.ui.isMobileLayout && state.ui.mobileView !== "split") setMobileView("split");
      if (!state.ui.isMobileLayout && state.ui.desktopView !== "split") setDesktopView("split");
    });

    bindPanelResizer();
    const handleViewportChange = () => {
      if (state.viewportFrame) return;
      state.viewportFrame = window.requestAnimationFrame(() => {
        state.viewportFrame = null;
        state.ui.isMobileLayout = mobileLayoutMedia.matches;
        setSidebarWidth(state.ui.sidebarWidth, { persist: false, notifyMap: false });
        applyUiState();
        syncMapControlsForLayout();
        scheduleDayNavOverflowHints();
      });
    };
    window.addEventListener("resize", handleViewportChange, { passive: true });
    mobileLayoutMedia.addEventListener?.("change", handleViewportChange);

    if ("ResizeObserver" in window) {
      state.mapResizeObserver = new ResizeObserver(() => notifyMapLayoutChanged());
      state.mapResizeObserver.observe(dom.mapPanel);
    }
  }

  function bindPanelResizer() {
    let activePointerId = null;
    let pointerStartX = 0;
    let widthAtPointerStart = 0;

    const applyPendingWidth = () => {
      state.sidebarResizeFrame = null;
      if (state.pendingSidebarWidth === null) return;
      setSidebarWidth(state.pendingSidebarWidth, { persist: false, notifyMap: true });
      state.pendingSidebarWidth = null;
    };

    const endResize = (event) => {
      if (activePointerId === null || (event.pointerId !== undefined && event.pointerId !== activePointerId)) return;
      if (state.sidebarResizeFrame) {
        window.cancelAnimationFrame(state.sidebarResizeFrame);
        applyPendingWidth();
      }
      const pointerId = activePointerId;
      activePointerId = null;
      if (dom.panelResizer.hasPointerCapture?.(pointerId)) dom.panelResizer.releasePointerCapture(pointerId);
      state.ui.resizing = false;
      applyUiState({ notifyMap: false });
      saveUiPreference("sidebarWidth", state.ui.sidebarWidth);
      notifyMapLayoutChanged({ settle: true });
    };

    dom.panelResizer.addEventListener("pointerdown", (event) => {
      if (event.button !== 0 || state.ui.isMobileLayout || state.ui.desktopView !== "split") return;
      event.preventDefault();
      activePointerId = event.pointerId;
      pointerStartX = event.clientX;
      widthAtPointerStart = state.ui.sidebarWidth;
      state.ui.resizing = true;
      applyUiState({ notifyMap: false });
      dom.panelResizer.setPointerCapture(activePointerId);
    });

    dom.panelResizer.addEventListener("pointermove", (event) => {
      if (event.pointerId !== activePointerId) return;
      state.pendingSidebarWidth = widthAtPointerStart + event.clientX - pointerStartX;
      if (!state.sidebarResizeFrame) {
        state.sidebarResizeFrame = window.requestAnimationFrame(applyPendingWidth);
      }
    });
    dom.panelResizer.addEventListener("pointerup", endResize);
    dom.panelResizer.addEventListener("pointercancel", endResize);
    dom.panelResizer.addEventListener("lostpointercapture", endResize);
    window.addEventListener("blur", () => endResize({}));
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && activePointerId !== null) endResize({});
    });
    dom.panelResizer.addEventListener("dblclick", () => {
      setSidebarWidth(defaultSidebarWidth(), { persist: true, notifyMap: true });
      notifyMapLayoutChanged({ settle: true });
    });
    dom.panelResizer.addEventListener("keydown", (event) => {
      const { minimum, maximum } = sidebarWidthBounds();
      const step = event.shiftKey ? 48 : 16;
      let nextWidth = null;
      if (event.key === "ArrowLeft") nextWidth = state.ui.sidebarWidth - step;
      if (event.key === "ArrowRight") nextWidth = state.ui.sidebarWidth + step;
      if (event.key === "Home") nextWidth = minimum;
      if (event.key === "End") nextWidth = maximum;
      if (nextWidth === null) return;
      event.preventDefault();
      setSidebarWidth(nextWidth, { persist: true, notifyMap: true });
      notifyMapLayoutChanged({ settle: true });
    });
  }

  function isMapPanelVisible() {
    const rect = dom.mapPanel.getBoundingClientRect();
    return !dom.mapPanel.inert && rect.width > 0 && rect.height > 0;
  }

  function notifyMapLayoutChanged(options = {}) {
    if (!state.mapReady || !state.map || !isMapPanelVisible()) return;
    if (!state.mapLayoutFrame) {
      state.mapLayoutFrame = window.requestAnimationFrame(() => {
        state.mapLayoutFrame = null;
        try {
          if (typeof state.map.resize === "function") state.map.resize();
          else state.AMap?.event?.trigger?.(state.map, "resize");
        } catch (error) {
          console.warn("[Roadbook] 地图尺寸更新失败", safeError(error));
        }
      });
    }
    if (options.settle) {
      window.clearTimeout(state.mapLayoutTimer);
      state.mapLayoutTimer = window.setTimeout(() => notifyMapLayoutChanged(), 120);
    }
  }

  function scheduleDayNavOverflowHints() {
    if (state.dayNavOverflowFrame) return;
    state.dayNavOverflowFrame = window.requestAnimationFrame(() => {
      state.dayNavOverflowFrame = null;
      updateDayNavOverflowHints();
    });
  }

  function updateDayNavOverflowHints() {
    const maximumScrollLeft = Math.max(0, dom.dayNav.scrollWidth - dom.dayNav.clientWidth);
    const canScrollLeft = maximumScrollLeft > 1 && dom.dayNav.scrollLeft > 1;
    const canScrollRight = maximumScrollLeft > 1 && dom.dayNav.scrollLeft < maximumScrollLeft - 1;
    const changed =
      canScrollLeft !== state.dayNavCanScrollLeft ||
      canScrollRight !== state.dayNavCanScrollRight;

    state.dayNavCanScrollLeft = canScrollLeft;
    state.dayNavCanScrollRight = canScrollRight;
    dom.dayNavContainer.classList.toggle("can-scroll-left", canScrollLeft);
    dom.dayNavContainer.classList.toggle("can-scroll-right", canScrollRight);
    if (changed && state.dataReady) updateTestSnapshotDataset();
  }

  function selectDay(value) {
    const nextDay = value === "overview" || value == null ? null : Number(value);
    if (nextDay !== null && !findDay(nextDay)) return;

    state.selectedDay = nextDay;
    for (const button of dom.dayNav.querySelectorAll("[data-day]")) {
      const active = nextDay === null ? button.dataset.day === "overview" : Number(button.dataset.day) === nextDay;
      if (active) {
        button.setAttribute("aria-current", "page");
        const targetLeft = button.offsetLeft - (dom.dayNav.clientWidth - button.offsetWidth) / 2;
        dom.dayNav.scrollTo({ left: Math.max(0, targetLeft), behavior: "smooth" });
        scheduleDayNavOverflowHints();
        window.setTimeout(scheduleDayNavOverflowHints, 260);
      } else {
        button.removeAttribute("aria-current");
      }
    }

    dom.roadbookPanel.scrollLeft = 0;

    renderSelectedContent();
    dom.content.scrollTo({ top: 0, behavior: "smooth" });
    updateMapContext();

    if (state.mapReady) {
      if (state.infoWindow) state.infoWindow.close();
      clearHighlightedMarker();
      applyMapMode();
      enqueueRelevantRoutes(100);
      window.setTimeout(fitCurrentView, 80);
    }
  }

  function setDayBranch(dayNumber, branchId, options = {}) {
    const day = findDay(dayNumber);
    if (!day?.branches?.length) return null;
    const normalizedBranchId = /^[AB]$/i.test(String(branchId || ""))
      ? `D${day.dayNumber}-${String(branchId).toUpperCase()}`
      : String(branchId || "");
    const branch = day.branches.find((candidate) => candidate.id === normalizedBranchId);
    if (!branch) return null;

    state.selectedBranchByDay.set(day.dayNumber, branch.id);
    saveBranchSelection(day.dayNumber, branch.id);

    if (state.selectedDay === day.dayNumber) {
      renderSelectedContent();
      updateMapContext();
      if (state.mapReady) {
        state.infoWindow?.close();
        clearHighlightedMarker();
        applyMapMode();
        enqueueRelevantRoutes(100);
        window.setTimeout(fitCurrentView, 80);
      }
      if (options.restoreFocus) {
        window.requestAnimationFrame(() => {
          const activeButton = [...dom.content.querySelectorAll("[data-branch-id]")].find(
            (button) => button.dataset.branchId === branch.id,
          );
          activeButton?.focus();
        });
      }
    }

    if (state.dataReady) updateTestSnapshotDataset();
    return branch.id;
  }

  async function initializeMap() {
    const config = window.ROADBOOK_CONFIG?.amap;
    if (!isValidAmapConfig(config)) {
      const error = new Error("AMAP_CONFIG_MISSING");
      error.code = "AMAP_CONFIG_MISSING";
      throw error;
    }

    window._AMapSecurityConfig = {
      securityJsCode: config.securityJsCode,
    };

    const AMap = await loadAmapScript(config);
    state.AMap = AMap;
    const mapDefaults = state.itinerary?.trip?.map || {};
    state.map = new AMap.Map("map", {
      zoom: Number(mapDefaults.initialZoom) || 5,
      center: parseLocation(mapDefaults.initialCenter) || getPoiCenter(),
      viewMode: "2D",
      resizeEnable: true,
      animateEnable: true,
      mapStyle: MAP_STYLE_META[state.ui.mapStyle].uri,
      features: ["bg", "road", "building", "point"],
    });

    try {
      state.mapControls.scale = new AMap.Scale({ position: "LB" });
    } catch (error) {
      console.warn("[Roadbook] 比例尺控件创建失败，底图仍可使用", safeError(error));
    }
    try {
      state.mapControls.toolBar = new AMap.ToolBar({ position: "RB", liteStyle: true });
    } catch (error) {
      console.warn("[Roadbook] 缩放控件创建失败，底图仍可使用", safeError(error));
    }
    syncMapControlsForLayout();

    state.infoWindow = new AMap.InfoWindow({
      offset: new AMap.Pixel(0, -60),
      closeWhenClickMap: true,
    });
    state.map.on("click", clearHighlightedMarker);
    state.infoWindow.on("close", clearHighlightedMarker);
    state.map.on("zoomend", () => {
      if (state.selectedDay === null) updateMarkerVisibility();
    });
  }

  function syncMapControlsForLayout() {
    if (!state.map) return;
    let changed = false;

    if (state.mapControls.scale && !state.mapControls.scaleAttached) {
      try {
        state.map.addControl(state.mapControls.scale);
        state.mapControls.scaleAttached = true;
        changed = true;
      } catch (error) {
        console.warn("[Roadbook] 比例尺控件加载失败，底图仍可使用", safeError(error));
      }
    }

    const shouldAttachToolBar = !state.ui.isMobileLayout;
    if (state.mapControls.toolBar && shouldAttachToolBar && !state.mapControls.toolBarAttached) {
      try {
        state.map.addControl(state.mapControls.toolBar);
        state.mapControls.toolBarAttached = true;
        changed = true;
      } catch (error) {
        console.warn("[Roadbook] 缩放控件加载失败，底图仍可使用", safeError(error));
      }
    }
    if (state.mapControls.toolBar && !shouldAttachToolBar && state.mapControls.toolBarAttached) {
      try {
        state.map.removeControl(state.mapControls.toolBar);
        state.mapControls.toolBarAttached = false;
        changed = true;
      } catch (error) {
        console.warn("[Roadbook] 缩放控件未能按手机布局移除", safeError(error));
      }
    }

    if (changed && state.dataReady) updateTestSnapshotDataset();
  }

  function isValidAmapConfig(config) {
    if (!config?.jsApiKey || !config?.securityJsCode) return false;
    return !/YOUR_|PLACEHOLDER|请填|替换|xxx/i.test(`${config.jsApiKey}${config.securityJsCode}`);
  }

  function loadAmapScript(config) {
    if (window.AMap?.Map) return Promise.resolve(window.AMap);

    return new Promise((resolve, reject) => {
      const callbackName = `__roadbookAmapReady_${Date.now()}`;
      const script = document.createElement("script");
      const version = config.version || "2.0";
      const timeout = window.setTimeout(() => {
        cleanup();
        reject(new Error("高德 JS API 加载超时"));
      }, 20000);

      function cleanup() {
        window.clearTimeout(timeout);
        try {
          delete window[callbackName];
        } catch {
          window[callbackName] = undefined;
        }
      }

      window[callbackName] = () => {
        cleanup();
        if (window.AMap?.Map) resolve(window.AMap);
        else reject(new Error("高德 JS API 未返回可用的 AMap 对象"));
      };

      script.async = true;
      script.src = `https://webapi.amap.com/maps?v=${encodeURIComponent(version)}&key=${encodeURIComponent(config.jsApiKey)}&plugin=AMap.Scale,AMap.ToolBar&callback=${callbackName}`;
      script.onerror = () => {
        cleanup();
        reject(new Error("高德 JS API 网络加载失败"));
      };
      document.head.appendChild(script);
    });
  }

  function createMarkers() {
    for (const poi of state.poiRegistry.values()) {
      const meta = markerMeta(poi.category);
      const content = document.createElement("div");
      content.className = `roadbook-marker ${poi.category}`;
      content.style.setProperty("--marker-color", meta.color);
      content.dataset.poiKey = poi.key;
      content.title = poi.displayName;
      content.innerHTML = `
        <div class="marker-visual" aria-hidden="true">
          <div class="marker-shell">${meta.markerSvg}</div>
          <span class="marker-tip"></span>
        </div>
      `;

      const marker = new state.AMap.Marker({
        position: poi.location,
        content,
        title: poi.displayName,
        anchor: "bottom-center",
        zIndex: markerZIndex(poi),
      });
      marker.on("click", () => focusPoi(poi.key));
      marker.setMap(state.map);
      state.markerRegistry.set(poi.key, {
        marker,
        content,
        poi,
        visible: false,
        active: false,
        highlighted: false,
        zIndex: markerZIndex(poi),
      });
    }
  }

  function createTransportSchematics() {
    for (const day of state.itinerary.days) {
      const contexts = [
        { branchId: null, segments: day.transportSegments || [] },
        ...(day.branches || []).map((branch) => ({
          branchId: branch.id,
          segments: branch.transportSegments || [],
        })),
      ];
      for (const context of contexts) {
        for (const segment of context.segments) {
          if (!segment?.id || !["flight", "rail"].includes(segment.mode)) continue;
          const schematicKey = schematicUsageKey(day.dayNumber, context.branchId, segment.id);
          if (state.schematicRegistry.has(schematicKey)) continue;
          const from = state.coordinateRegistry.get(segment.fromPoiKey);
          const to = state.coordinateRegistry.get(segment.toPoiKey);
          if (!from || !to) continue;

          const flight = segment.mode === "flight";
          const overlay = new state.AMap.Polyline({
            path: [from.location, to.location],
            strokeColor: flight ? "#4a7290" : "#766a98",
            strokeWeight: flight ? 4 : 3,
            strokeOpacity: 0.68,
            strokeStyle: "dashed",
            strokeDasharray: flight ? [14, 12] : [4, 8],
            lineJoin: "round",
            lineCap: "round",
            geodesic: flight,
            zIndex: flight ? 64 : 68,
          });
          overlay.setMap(state.map);
          state.schematicRegistry.set(schematicKey, {
            key: schematicKey,
            segmentId: segment.id,
            dayNumber: day.dayNumber,
            branchId: context.branchId,
            overlay,
            mode: segment.mode,
            visualVisible: true,
          });
        }
      }
    }
  }

  function focusPoi(key) {
    if (!state.mapReady) return;
    const entry = state.markerRegistry.get(key);
    if (!entry) return;

    clearHighlightedMarker();
    state.highlightedPoiKey = key;
    updateMarkerVisibility();

    const zoom = Math.max(Number(state.map.getZoom?.() || 0), 13);
    try {
      state.map.setZoomAndCenter(zoom, entry.poi.location, false, 520);
    } catch {
      state.map.setZoom(zoom);
      state.map.panTo(entry.poi.location);
    }

    state.infoWindow.setContent(renderInfoWindow(entry.poi));
    state.infoWindow.open(state.map, entry.poi.location);
  }

  function renderInfoWindow(poi) {
    const meta = markerMeta(poi.category);
    const days = (poi.days || []).map((day) => `D${day}`).join(" · ");
    const address = poi.displayAddress || poi.resolution?.displayAddress || poi.selected.address || poi.selected.city || "地址以高德 POI 为准";
    const activeWarning = activeWarnings(poi.warnings)[0];
    const facilityDiffers = Boolean(
      poi.isProxy
      && poi.routingFacilityCategory
      && poi.routingFacilityCategory !== poi.category,
    );
    const note = poi.isProxy && poi.resolution?.showProxyNotice === true
      ? poi.resolution?.proxyNotice || `路线定位使用已确认的邻近高德点“${poi.selected.name}”，页面保留原行程名称。`
      : facilityDiffers
        ? `车辆导航点：${poi.selected.name}`
        : activeWarning?.message || "";
    return `
      <div class="poi-info-window">
        <span class="info-type">${meta.label}${days ? ` · ${escapeHtml(days)}` : ""}</span>
        <h4>${escapeHtml(poi.displayName)}</h4>
        <p>${escapeHtml(address)}</p>
        ${note ? `<p class="info-note">${escapeHtml(note)}</p>` : ""}
      </div>
    `;
  }

  function clearHighlightedMarker() {
    if (!state.highlightedPoiKey) return;
    state.highlightedPoiKey = null;
    updateMarkerVisibility();
  }

  function markerZIndex(poi, options = {}) {
    if (options.highlighted) return MARKER_Z_INDEX.highlighted;
    const level = options.active ? MARKER_Z_INDEX.active : MARKER_Z_INDEX.overview;
    return level[poi?.category] || level.stop;
  }

  function setMarkerZIndex(entry, zIndex) {
    entry.zIndex = zIndex;
    if (typeof entry.marker.setzIndex === "function") entry.marker.setzIndex(zIndex);
    else entry.marker.setOptions?.({ zIndex });
  }

  function updateMarkerVisibility() {
    if (!state.mapReady) return;
    const selected = state.selectedDay;
    const activePoiKeys = selected === null
      ? null
      : new Set(getDisplayedPoiKeysForDay(findDay(selected)));
    const zoom = Number(state.map.getZoom?.()) || 0;

    for (const [key, entry] of state.markerRegistry) {
      const highlighted = key === state.highlightedPoiKey;
      const active = Boolean(selected !== null && activePoiKeys.has(key));
      const minimumZoom = OVERVIEW_MARKER_MIN_ZOOM[entry.poi.category] ?? OVERVIEW_MARKER_MIN_ZOOM.stop;
      const visible = selected === null
        ? highlighted || zoom >= minimumZoom
        : active || highlighted;

      if (visible) entry.marker.show();
      else entry.marker.hide();

      entry.visible = visible;
      entry.active = active;
      entry.highlighted = highlighted;
      entry.content.classList.toggle("active", active);
      entry.content.classList.toggle("highlighted", highlighted);
      entry.content.classList.toggle(
        "muted",
        selected === null && ["service", "parking", "stop"].includes(entry.poi.category),
      );
      setMarkerZIndex(entry, markerZIndex(entry.poi, { active, highlighted }));
    }

    if (state.dataReady) updateTestSnapshotDataset();
  }

  function applyMapMode() {
    if (!state.mapReady) return;
    const selected = state.selectedDay;
    updateMarkerVisibility();

    for (const route of state.routeRegistry.values()) {
      if (!route.overlay) continue;
      styleDrivingOverlay(route);
    }

    for (const schematic of state.schematicRegistry.values()) {
      const visible = selected === null
        || getDisplayedSchematicKeysForDay(findDay(selected)).includes(schematic.key);
      if (visible) schematic.overlay.show();
      else schematic.overlay.hide();
      schematic.visualVisible = visible;
      schematic.overlay.setOptions({
        strokeOpacity: selected ? 0.84 : 0.48,
        strokeWeight: selected ? (schematic.mode === "flight" ? 5 : 4) : schematic.mode === "flight" ? 3 : 2,
      });
    }
    updateRouteStatus();
  }

  function styleDrivingOverlay(route) {
    const selected = state.selectedDay;
    const displayedRouteKeys = selected === null
      ? null
      : new Set(getDisplayedRouteKeysForDay(findDay(selected)));
    const visible = selected === null || displayedRouteKeys.has(route.key);
    route.visualVisible = visible;
    if (!visible) {
      route.directionVisible = false;
      route.visualStyle = null;
      route.overlay.setOptions({ showDir: false });
      route.overlay.hide();
      return;
    }

    route.overlay.show();

    const primaryDay = selected || route.applicableDays?.[0] || 1;
    const mode = selected ? "selected" : "overview";
    const certainty = getRouteVisualCertainty(route, selected);
    const visual = DRIVING_ROUTE_VISUAL[mode][certainty];
    const showDirection = selected !== null;
    const options = {
      isOutline: true,
      outlineColor: DRIVING_ROUTE_VISUAL.outlineColor,
      borderWeight: visual.borderWeight,
      strokeColor: dayColor(primaryDay),
      strokeWeight: visual.strokeWeight,
      strokeOpacity: visual.strokeOpacity,
      strokeStyle: "solid",
      lineJoin: "round",
      lineCap: "round",
      showDir: showDirection,
      zIndex: visual.zIndex,
    };
    route.directionVisible = showDirection;
    route.visualStyle = { mode, certainty, ...options };
    route.overlay.setOptions(options);
  }

  function fitCurrentView() {
    if (!state.mapReady || !isMapPanelVisible()) return;
    const overlays = [];
    const selected = state.selectedDay;
    const displayedPoiKeys = selected === null
      ? null
      : new Set(getDisplayedPoiKeysForDay(findDay(selected)));
    const displayedRouteKeys = selected === null
      ? null
      : new Set(getDisplayedRouteKeysForDay(findDay(selected)));

    for (const [key, entry] of state.markerRegistry) {
      if (selected === null || displayedPoiKeys.has(key)) overlays.push(entry.marker);
    }
    for (const route of state.routeRegistry.values()) {
      if (route.overlay && (selected === null || displayedRouteKeys.has(route.key))) overlays.push(route.overlay);
    }
    for (const schematic of state.schematicRegistry.values()) {
      if (
        selected === null
        || getDisplayedSchematicKeysForDay(findDay(selected)).includes(schematic.key)
      ) {
        overlays.push(schematic.overlay);
      }
    }

    if (!overlays.length) return;
    try {
      state.map.setFitView(overlays, false, [70, 70, 70, 70], selected ? 14 : 7);
    } catch (error) {
      console.warn("[Roadbook] 自动调整地图视野失败", safeError(error));
    }
  }

  function restoreGeometryCache() {
    for (const route of state.routeRegistry.values()) {
      const cached = readStaticGeometry(route) || readLocalGeometry(route);
      if (!cached) continue;
      route.geometryState = "cached";
      route.geometryPath = cached.path;
      route.geometrySource = cached.cacheSource;
      route.geometryCapturedAt = cached.capturedAt || null;
      createDrivingOverlay(route);
    }
    updateRouteStateElements();
    updateRouteStatus();
  }

  function enqueueAllRoutes() {
    enqueueRelevantRoutes(20);
  }

  function enqueueRelevantRoutes(priority) {
    const routes = relevantRoutes();
    for (const route of routes) enqueueRoute(route, priority);

    if (state.selectedDay !== null) {
      const relevantRouteKeys = new Set(routes.map((route) => route.key));
      for (const route of state.routeRegistry.values()) {
        if (!relevantRouteKeys.has(route.key)) enqueueRoute(route, 10);
      }
    }
    processRouteQueue();
  }

  function enqueueRoute(route, priority) {
    if (!state.mapReady || ["cached", "loaded", "loading"].includes(route.geometryState)) return;
    if (route.queued) {
      route.priority = Math.max(route.priority, priority);
      const queuedItem = state.queue.find((item) => item.route === route);
      if (queuedItem) queuedItem.priority = route.priority;
      return;
    }
    route.queued = true;
    route.priority = priority;
    route.geometryState = "queued";
    state.queue.push({ route, priority, sequence: state.queueSequence++ });
    updateRouteStateElements();
    updateRouteStatus();
  }

  function processRouteQueue() {
    if (!state.mapReady) return;
    if (state.queueTimer) return;
    state.queue.sort((a, b) => b.priority - a.priority || a.sequence - b.sequence);
    while (state.activeRequests < MAX_CONCURRENT_ROUTES && state.queue.length) {
      const waitMs = Math.max(0, state.nextRouteStartAt - Date.now());
      if (waitMs > 0) {
        state.queueTimer = window.setTimeout(() => {
          state.queueTimer = null;
          processRouteQueue();
        }, waitMs);
        return;
      }

      const item = state.queue.shift();
      const route = item.route;
      route.queued = false;
      if (["cached", "loaded", "loading"].includes(route.geometryState)) continue;
      state.activeRequests += 1;
      state.nextRouteStartAt = Date.now() + MIN_ROUTE_START_INTERVAL_MS;
      loadRouteGeometry(route)
        .catch(() => {})
        .finally(() => {
          state.activeRequests -= 1;
          processRouteQueue();
        });
    }
  }

  async function loadRouteGeometry(route) {
    route.geometryState = "loading";
    route.attempt += 1;
    route.lastError = null;
    updateRouteStateElements();
    updateRouteStatus();

    try {
      const path = await requestDrivingGeometry(route);
      const capturedAt = new Date().toISOString();
      route.geometryPath = path;
      route.geometryState = "loaded";
      route.geometrySource = "amap-driving";
      route.geometryCapturedAt = capturedAt;
      writeGeometry(route, path, capturedAt);
      createDrivingOverlay(route);
      applyMapMode();
    } catch (error) {
      route.geometryState = "failed";
      route.lastError = safeError(error);
      console.error(`[Roadbook] Driving geometry 加载失败：${route.segmentId}`, route.lastError);
      updateRouteStateElements();
      updateRouteStatus();
      throw error;
    }
  }

  async function requestDrivingGeometry(route) {
    state.drivingRequestCount += 1;
    await ensureDrivingPlugin();
    return new Promise((resolve, reject) => {
      const origin = parseLocation(route.origin?.location);
      const destination = parseLocation(route.destination?.location);
      const waypoints = (route.waypoints || [])
        .map((waypoint) => parseLocation(waypoint.location))
        .filter(Boolean);

      if (!origin || !destination) {
        reject(new Error("路线缺少已确认的起点或终点坐标"));
        return;
      }

      let driving;
      try {
        driving = new state.AMap.Driving({
          policy: state.AMap.DrivingPolicy?.LEAST_TIME ?? 0,
          ferry: 1,
          hideMarkers: true,
          autoFitView: false,
        });
      } catch (error) {
        reject(error);
        return;
      }

      const options = waypoints.length
        ? { waypoints: waypoints.map((point) => new state.AMap.LngLat(point[0], point[1])) }
        : {};

      const callback = (status, result) => {
        if (status !== "complete") {
          const detail =
            typeof result === "string"
              ? result
              : result?.info || result?.message || result?.status || "";
          reject(new Error(`高德驾车规划返回 ${status}${detail ? `：${detail}` : ""}`));
          return;
        }
        const path = extractDrivingPath(result);
        if (path.length < 2) {
          reject(new Error("高德驾车规划成功，但响应中没有可用的 steps.path geometry"));
          return;
        }
        resolve(path);
      };

      try {
        driving.search(
          new state.AMap.LngLat(origin[0], origin[1]),
          new state.AMap.LngLat(destination[0], destination[1]),
          options,
          callback,
        );
      } catch (error) {
        reject(error);
      }
    });
  }

  function extractDrivingPath(result) {
    const routes = Array.isArray(result?.routes)
      ? result.routes
      : Array.isArray(result?.route?.paths)
        ? result.route.paths
        : [];

    const selectedRoute = routes[0];
    if (!selectedRoute) return [];
    const merged = [];
    const steps = Array.isArray(selectedRoute.steps) ? selectedRoute.steps : [];
    for (const step of steps) appendPath(merged, step?.path);
    return merged.length >= 2 ? normalizeGeometryPath(merged) : [];
  }

  function appendPath(target, source) {
    if (!Array.isArray(source)) return;
    for (const point of source) {
      const normalized = normalizeLngLat(point);
      if (!normalized) continue;
      const previous = target[target.length - 1];
      if (!previous || previous[0] !== normalized[0] || previous[1] !== normalized[1]) {
        target.push(normalized);
      }
    }
  }

  function normalizeGeometryPath(path) {
    const normalized = [];
    for (const point of path) {
      const parsed = normalizeLngLat(point);
      if (!parsed) continue;
      const rounded = [roundCoordinate(parsed[0]), roundCoordinate(parsed[1])];
      const previous = normalized[normalized.length - 1];
      if (!previous || previous[0] !== rounded[0] || previous[1] !== rounded[1]) normalized.push(rounded);
    }
    return normalized;
  }

  function normalizeLngLat(point) {
    if (Array.isArray(point) && point.length >= 2) {
      const lng = Number(point[0]);
      const lat = Number(point[1]);
      return Number.isFinite(lng) && Number.isFinite(lat) ? [lng, lat] : null;
    }
    if (point && typeof point.getLng === "function" && typeof point.getLat === "function") {
      const lng = Number(point.getLng());
      const lat = Number(point.getLat());
      return Number.isFinite(lng) && Number.isFinite(lat) ? [lng, lat] : null;
    }
    if (point && Number.isFinite(Number(point.lng)) && Number.isFinite(Number(point.lat))) {
      return [Number(point.lng), Number(point.lat)];
    }
    return null;
  }

  function createDrivingOverlay(route) {
    if (!state.mapReady || !route.geometryPath?.length) return;
    if (route.overlay) {
      route.overlay.setPath(route.geometryPath);
      return;
    }

    route.overlay = new state.AMap.Polyline({
      path: route.geometryPath,
      isOutline: true,
      outlineColor: DRIVING_ROUTE_VISUAL.outlineColor,
      borderWeight: DRIVING_ROUTE_VISUAL.overview.normal.borderWeight,
      strokeColor: dayColor(route.applicableDays?.[0] || 1),
      strokeWeight: DRIVING_ROUTE_VISUAL.overview.normal.strokeWeight,
      strokeOpacity: DRIVING_ROUTE_VISUAL.overview.normal.strokeOpacity,
      strokeStyle: "solid",
      lineJoin: "round",
      lineCap: "round",
      showDir: false,
      zIndex: DRIVING_ROUTE_VISUAL.overview.normal.zIndex,
    });
    route.overlay.setMap(state.map);
    styleDrivingOverlay(route);
  }

  function geometryIdentity(route) {
    const origin = canonicalLocation(route.origin?.location);
    const destination = canonicalLocation(route.destination?.location);
    const waypoints = (route.waypoints || []).map((waypoint) => canonicalLocation(waypoint.location)).join(";");
    return [
      `v${GEOMETRY_CACHE_VERSION}`,
      DRIVING_POLICY_NAME,
      origin,
      destination,
      waypoints || "none",
    ].join("|");
  }

  function geometryStorageKey(route) {
    return `${GEOMETRY_CACHE_PREFIX}${fnv1a32(geometryIdentity(route))}`;
  }

  function readStaticGeometry(route) {
    const item = state.routeGeometryCache?.items?.[route.key];
    if (!item) return null;

    const mismatch = staticGeometryMismatch(route, item);
    if (mismatch) {
      warnInvalidStaticGeometry(route, mismatch);
      return null;
    }

    return {
      path: normalizeGeometryPath(item.path),
      capturedAt: item.capturedAt || null,
      cacheSource: "static",
    };
  }

  function staticGeometryMismatch(route, item) {
    if (item.routeKey !== route.key) return "routeKey 不匹配";
    if (item.segmentId !== route.segmentId) return "segmentId 不匹配";
    if (item.geometryIdentity !== geometryIdentity(route)) return "geometryIdentity 不匹配";
    if (item.geometryCacheVersion !== GEOMETRY_CACHE_VERSION) return "geometry cache version 不匹配";
    if (item.drivingPolicy !== DRIVING_POLICY_NAME) return "driving policy 不匹配";
    if (!endpointMatches(item.origin, route.origin)) return "origin 不匹配";
    if (!endpointMatches(item.destination, route.destination)) return "destination 不匹配";
    if (!waypointsMatch(item.waypoints, route.waypoints)) return "waypoints 不匹配";
    if (!geometrySourceMatches(item.source)) return "geometry source 不合法";
    if (!isValidGeometryPath(item.path)) return "path 不合法";
    if (item.pointCount !== item.path.length) return "pointCount 与 path 不一致";
    return null;
  }

  function endpointMatches(actual, expected) {
    return (
      String(actual?.poiId || "") === String(expected?.poiId || "") &&
      canonicalLocation(actual?.location) === canonicalLocation(expected?.location)
    );
  }

  function waypointsMatch(actual, expected) {
    const actualWaypoints = Array.isArray(actual) ? actual : [];
    const expectedWaypoints = Array.isArray(expected) ? expected : [];
    return (
      actualWaypoints.length === expectedWaypoints.length &&
      actualWaypoints.every((waypoint, index) => endpointMatches(waypoint, expectedWaypoints[index]))
    );
  }

  function geometrySourceMatches(source) {
    return Object.entries(ROUTE_GEOMETRY_SOURCE).every(([key, value]) => source?.[key] === value);
  }

  function warnInvalidStaticGeometry(route, reason) {
    if (state.staticGeometryWarnings.has(route.key)) return;
    state.staticGeometryWarnings.add(route.key);
    console.warn(`[Roadbook] 已忽略不匹配的静态 geometry：${route.segmentId}（${reason}）`);
  }

  function readLocalGeometry(route) {
    if (!state.storageAvailable) return null;

    const storageKey = geometryStorageKey(route);
    try {
      const raw = window.localStorage.getItem(storageKey);
      if (!raw) return null;
      const cached = JSON.parse(raw);
      if (
        cached?.version !== GEOMETRY_CACHE_VERSION ||
        cached?.key !== geometryIdentity(route) ||
        (cached?.routeKey && cached.routeKey !== route.key) ||
        (cached?.segmentId && cached.segmentId !== route.segmentId) ||
        !isValidGeometryPath(cached?.path)
      ) {
        window.localStorage.removeItem(storageKey);
        return null;
      }
      return {
        path: normalizeGeometryPath(cached.path),
        capturedAt: cached.timestamp || null,
        cacheSource: "localStorage",
      };
    } catch (error) {
      try {
        window.localStorage.removeItem(storageKey);
      } catch {
        state.storageAvailable = false;
      }
      console.warn(`[Roadbook] 已忽略损坏的 geometry 缓存：${route.segmentId}`, safeError(error));
      return null;
    }
  }

  function writeGeometry(route, path, capturedAt) {
    if (!state.storageAvailable) return;
    const value = {
      version: GEOMETRY_CACHE_VERSION,
      key: geometryIdentity(route),
      routeKey: route.key,
      segmentId: route.segmentId,
      drivingPolicy: DRIVING_POLICY_NAME,
      timestamp: capturedAt,
      source: ROUTE_GEOMETRY_SOURCE,
      path,
    };
    try {
      window.localStorage.setItem(geometryStorageKey(route), JSON.stringify(value));
    } catch (error) {
      console.warn(`[Roadbook] geometry 未能写入 localStorage，当前页面仍会继续使用：${route.segmentId}`, safeError(error));
    }
  }

  function canUseLocalStorage() {
    try {
      const key = `${GEOMETRY_CACHE_PREFIX}probe`;
      window.localStorage.setItem(key, "1");
      window.localStorage.removeItem(key);
      return true;
    } catch {
      return false;
    }
  }

  function isValidGeometryPath(path) {
    return (
      Array.isArray(path) &&
      path.length >= 2 &&
      path.every(
        (point) =>
          Array.isArray(point) &&
          point.length === 2 &&
          Number.isFinite(Number(point[0])) &&
          Number.isFinite(Number(point[1])) &&
          Number(point[0]) >= -180 &&
          Number(point[0]) <= 180 &&
          Number(point[1]) >= -90 &&
          Number(point[1]) <= 90,
      )
    );
  }

  function retryRelevantFailedRoutes() {
    for (const route of relevantRoutes()) {
      if (route.geometryState !== "failed") continue;
      route.geometryState = "pending";
      route.lastError = null;
      enqueueRoute(route, 120);
    }
    processRouteQueue();
  }

  function updateRouteStateElements() {
    for (const element of document.querySelectorAll("[data-route-state]")) {
      const route = state.routeRegistry.get(element.dataset.routeKey);
      if (!route) continue;
      element.dataset.state = route.geometryState;
      element.textContent = "自驾";
      if (route.lastError) element.title = route.lastError;
      else element.removeAttribute("title");
    }
  }

  function clearRouteStatusHideTimer() {
    if (state.routeStatusHideTimer !== null) {
      window.clearTimeout(state.routeStatusHideTimer);
      state.routeStatusHideTimer = null;
    }
    state.routeStatusSequence += 1;
  }

  function setRouteStatus(status, title, detail, options = {}) {
    clearRouteStatusHideTimer();
    state.routeStatusState = status;
    state.routeStatusVisible = true;
    dom.routeStatusCard.classList.remove("loading", "complete", "warning", "is-hidden");
    dom.routeStatusCard.classList.add(status);
    dom.routeStatusCard.removeAttribute("aria-hidden");
    dom.routeStatusTitle.textContent = title;
    dom.routeStatusDetail.textContent = detail;
    dom.retryRoutesButton.hidden = options.retry !== true;

    if (status === "complete") {
      const sequence = state.routeStatusSequence;
      state.routeStatusHideTimer = window.setTimeout(() => {
        state.routeStatusHideTimer = null;
        if (state.routeStatusState !== "complete" || state.routeStatusSequence !== sequence) return;
        state.routeStatusVisible = false;
        dom.routeStatusCard.classList.add("is-hidden");
        dom.routeStatusCard.setAttribute("aria-hidden", "true");
        if (state.dataReady) updateTestSnapshotDataset();
      }, ROUTE_STATUS_COMPLETE_HIDE_DELAY_MS);
    }

    if (state.dataReady) updateTestSnapshotDataset();
  }

  function updateRouteStatus() {
    const routes = relevantRoutes();
    const total = routes.length;
    const counts = countRouteStates(routes);
    const sourceCounts = countGeometrySources(routes);
    dom.appShell.dataset.drivingRequestCount = String(state.drivingRequestCount);
    dom.appShell.dataset.staticGeometryCount = String(sourceCounts.static);
    const ready = counts.cached + counts.loaded;
    const failed = counts.failed;
    const pending = counts.pending + counts.queued + counts.loading;
    const scope = state.selectedDay ? `D${state.selectedDay}` : "全程";

    if (!state.mapReady) {
      setRouteStatus("warning", "道路暂未加载", "行程内容仍可正常查看");
      return;
    }

    if (!total) {
      setRouteStatus("complete", `${scope}无需驾车道路`, "地图地点已经就绪");
      return;
    }

    if (failed > 0) {
      setRouteStatus(
        "warning",
        `${scope}有 ${failed} 条道路加载失败`,
        `${ready}/${total} 条已就绪；可稍后单独重试`,
        { retry: true },
      );
      return;
    }

    if (pending > 0) {
      setRouteStatus(
        "loading",
        state.selectedDay ? `正在加载 ${scope} 真实道路` : "正在逐步补齐全程道路",
        `${ready}/${total} 条已就绪${formatGeometrySources(sourceCounts)}`,
      );
      return;
    }

    setRouteStatus(
      "complete",
      `${scope}道路已就绪`,
      `${ready}/${total} 条真实道路${formatGeometrySources(sourceCounts)}`,
    );
  }

  function countRouteStates(routes) {
    return routes.reduce(
      (counts, route) => {
        counts[route.geometryState] = (counts[route.geometryState] || 0) + 1;
        return counts;
      },
      { pending: 0, queued: 0, loading: 0, cached: 0, loaded: 0, failed: 0 },
    );
  }

  function countGeometrySources(routes) {
    return routes.reduce(
      (counts, route) => {
        if (route.geometrySource && Object.hasOwn(counts, route.geometrySource)) counts[route.geometrySource] += 1;
        return counts;
      },
      { static: 0, localStorage: 0, "amap-driving": 0 },
    );
  }

  function formatGeometrySources(counts) {
    const parts = [];
    if (counts.static) parts.push(`${counts.static} 条静态缓存`);
    if (counts.localStorage) parts.push(`${counts.localStorage} 条本机缓存`);
    if (!parts.length) return "";
    return `，${parts.join("，")}`;
  }

  function relevantRoutes() {
    const routes = [...state.routeRegistry.values()];
    if (state.selectedDay === null) return routes;
    const routeKeys = new Set(getDisplayedRouteKeysForDay(findDay(state.selectedDay)));
    return routes.filter((route) => routeKeys.has(route.key));
  }

  function updateMapContext() {
    if (!state.itinerary) return;
    if (state.selectedDay === null) {
      const trip = state.itinerary.trip;
      const mapTitle = trip.mapTitle || trip.shortTitle || trip.title || "完整旅程";
      dom.mapContext.innerHTML = `<span class="map-context-kicker">全程地图</span><strong>${escapeHtml(mapTitle)}</strong>`;
      return;
    }
    const day = findDay(state.selectedDay);
    dom.mapContext.innerHTML = `<span class="map-context-kicker">D${day.dayNumber} · ${escapeHtml(formatDayDate(day))}</span><strong>${escapeHtml(day.title)}</strong>`;
  }

  function showMapMessage(title, detail) {
    dom.mapMessageTitle.textContent = title;
    dom.mapMessageDetail.textContent = detail;
    dom.mapMessage.hidden = false;
  }

  function mapErrorMessage(error) {
    if (error?.code === "AMAP_CONFIG_MISSING" || error?.message === "AMAP_CONFIG_MISSING") {
      return "高德 JS API 尚未配置。请在 config.js 中填写 Web 端（JS API）Key 与 securityJsCode；页面不会使用或暴露 Web 服务 Key。";
    }
    return "请检查网络、高德 Web 端 Key 的域名白名单及 securityJsCode 配置。左侧 Roadbook 仍可独立使用。";
  }

  function getDayPois(day) {
    return uniqueBy(
      (day?.poiKeys || []).map((key) => state.poiRegistry.get(key)).filter(Boolean),
      (poi) => poi.key,
    );
  }

  function getSelectedBranch(day) {
    if (!day?.branches?.length) return null;
    const selectedId = state.selectedBranchByDay.get(day.dayNumber);
    const fallbackId = day.defaultBranchId;
    return day.branches.find((branch) => branch.id === selectedId)
      || day.branches.find((branch) => branch.id === fallbackId)
      || day.branches[0]
      || null;
  }

  function getDayDisplayContext(dayOrNumber) {
    const day = typeof dayOrNumber === "object" ? dayOrNumber : findDay(dayOrNumber);
    if (!day) {
      return {
        day: null,
        branch: null,
        routeSummary: "",
        selfDriveEstimate: null,
        schedule: [],
        transportSegments: [],
        poiKeys: [],
        markerPoiKeys: [],
        routeKeys: [],
        schematicKeys: [],
      };
    }

    const branch = day.branches?.length ? getSelectedBranch(day) : null;
    const transportSegments = [...(branch?.transportSegments || day.transportSegments || [])];
    const schedule = [...(branch?.schedule || day.schedule || [])];
    const routeKeys = uniqueBy(
      transportSegments
        .filter((segment) => segment.mode === "driving" && segment.routeCacheKey)
        .map((segment) => segment.routeCacheKey),
      (key) => key,
    );

    let poiKeys;
    if (branch) {
      const candidates = [];
      for (const segment of transportSegments) {
        if (segment.fromPoiKey) candidates.push(segment.fromPoiKey);
        if (segment.toPoiKey) candidates.push(segment.toPoiKey);
      }
      for (const item of schedule) candidates.push(...(item.poiKeys || []));
      candidates.push(...(branch.poiKeys || []));
      if (day.accommodation?.poiKey) candidates.push(day.accommodation.poiKey);
      poiKeys = uniqueBy(candidates, (key) => key);
    } else {
      poiKeys = uniqueBy([...(day.poiKeys || [])], (key) => key);
    }

    return {
      day,
      branch,
      routeSummary: branch?.routeSummary || day.routeSummary || "",
      selfDriveEstimate: branch?.selfDriveEstimate || day.selfDriveEstimate || null,
      schedule,
      transportSegments,
      poiKeys,
      markerPoiKeys: poiKeys.filter((key) => state.poiRegistry.has(key)),
      routeKeys,
      schematicKeys: transportSegments
        .filter((segment) => ["flight", "rail"].includes(segment.mode) && segment.id)
        .map((segment) => schematicUsageKey(day.dayNumber, branch?.id || null, segment.id)),
    };
  }

  function getDisplayedPoiKeysForDay(day) {
    return getDayDisplayContext(day).markerPoiKeys;
  }

  function getDisplayedRouteKeysForDay(day) {
    return getDayDisplayContext(day).routeKeys;
  }

  function getDisplayedSchematicKeysForDay(day) {
    return getDayDisplayContext(day).schematicKeys;
  }

  function getRouteVisualCertainty(route, dayNumber = state.selectedDay) {
    const usages = state.routeUsageRegistry.get(route.key) || [];
    if (dayNumber === null) {
      return usages.length && usages.every((usage) => (
        usage.segmentExecutionConditional
        || usage.branchActivationConditional
        || ["fallback", "alternative"].includes(usage.displayRole)
        || ["fallback", "alternative"].includes(usage.branchDisplayRole)
        || usage.isDefaultBranch === false
      ))
        ? "conditional"
        : "normal";
    }

    const day = findDay(dayNumber);
    const context = getDayDisplayContext(day);
    const contextualUsages = usages.filter(
      (usage) =>
        usage.dayNumber === Number(dayNumber)
        && usage.branchId === (context.branch?.id || null),
    );
    if (!contextualUsages.length) return route.conditional ? "conditional" : "normal";
    return contextualUsages.every((usage) => usage.segmentExecutionConditional)
      ? "conditional"
      : "normal";
  }

  function schematicUsageKey(dayNumber, branchId, segmentId) {
    return `${dayNumber}|${branchId || "day"}|${segmentId}`;
  }

  function findDay(dayNumber) {
    return state.itinerary?.days.find((day) => day.dayNumber === Number(dayNumber));
  }

  function poiName(key) {
    if (!key) return "未固定地点";
    return state.coordinateRegistry.get(key)?.displayName
      || state.poiCache?.items?.[key]?.originalName
      || key;
  }

  function inferPoiCategory(poi) {
    if (Object.hasOwn(MARKER_META, poi.displayCategory)) return poi.displayCategory;
    const usages = new Set(
      (poi.usages || []).map((usage) => String(usage || "").trim().toLowerCase()),
    );
    const selectedType = String(poi.selected?.type || "").toLowerCase();
    const hasUsage = (...values) => values.some((value) => usages.has(value));

    if (
      hasUsage("hotel", "accommodation", "lodging") ||
      /住宿服务|宾馆酒店|旅馆/.test(selectedType)
    ) {
      return "hotel";
    }

    if (
      hasUsage(
        "flight_origin",
        "flight_destination",
        "flight_arrival",
        "flight_departure",
        "airport_complex",
      )
    ) {
      return "airport";
    }

    if (hasUsage("rail_station", "rail_origin", "rail_destination")) return "station";

    if (hasUsage("visitor_center", "scenic_transfer_hub")) return "service";
    if (hasUsage("parking", "parking_area")) return "parking";

    if (
      hasUsage(
        "park_entry",
        "road_entry",
        "driving_waypoint",
        "conditional_park_exit",
        "car_rental_return",
        "luggage_storage",
      )
    ) {
      return "stop";
    }

    if (/机场相关|飞机场/.test(selectedType)) return "airport";
    if (/地铁站|火车站|铁路车站/.test(selectedType)) return "station";
    if (/服务中心|游客中心/.test(selectedType)) return "service";
    if (/停车场/.test(selectedType)) return "parking";
    if (/售票处|汽车租赁|公交车站|交通服务设施/.test(selectedType)) {
      return "stop";
    }

    if (hasUsage("attraction", "attraction_area", "viewpoint", "walking_area")) {
      return "sight";
    }
    if (/风景名胜|旅游景点|观景点|博物馆/.test(selectedType)) return "sight";
    return "stop";
  }

  function isActiveWarning(warning) {
    return typeof warning === "string" || warning?.status !== "resolved";
  }

  function activeWarnings(warnings) {
    return (Array.isArray(warnings) ? warnings : []).filter(isActiveWarning);
  }

  function markerMeta(category) {
    return MARKER_META[category] || MARKER_META.stop;
  }

  function dayColor(dayNumber) {
    return DAY_COLORS[(Number(dayNumber) - 1 + DAY_COLORS.length) % DAY_COLORS.length];
  }

  function formatDayDate(day) {
    const date = new Date(`${day.date}T00:00:00`);
    const month = Number.isNaN(date.valueOf()) ? day.date : `${date.getMonth() + 1}月${date.getDate()}日`;
    return `${month} · ${day.weekday || ""}`;
  }

  function formatDate(value) {
    if (!value) return "—";
    const date = new Date(`${value}T00:00:00`);
    return Number.isNaN(date.valueOf()) ? value : `${date.getFullYear()}.${String(date.getMonth() + 1).padStart(2, "0")}.${String(date.getDate()).padStart(2, "0")}`;
  }

  function formatDistance(meters) {
    const value = Number(meters);
    if (!Number.isFinite(value)) return "—";
    if (value < 1000) return `${Math.round(value)} 米`;
    return `约 ${(value / 1000).toFixed(value >= 100000 ? 1 : 1)} 公里`;
  }

  function formatDuration(seconds) {
    const value = Number(seconds);
    if (!Number.isFinite(value)) return "—";
    const totalMinutes = Math.round(value / 60);
    const hours = Math.floor(totalMinutes / 60);
    const minutes = totalMinutes % 60;
    return hours ? `约 ${hours}小时${minutes ? `${minutes}分` : ""}` : `约 ${minutes} 分钟`;
  }

  function parseLocation(value) {
    if (Array.isArray(value)) return normalizeLngLat(value);
    if (typeof value !== "string") return null;
    const [lng, lat] = value.split(",").map(Number);
    return Number.isFinite(lng) && Number.isFinite(lat) ? [lng, lat] : null;
  }

  function getPoiCenter() {
    const points = [...state.poiRegistry.values()].map((poi) => poi.location).filter(Boolean);
    if (!points.length) return [104.1954, 35.8617];
    const totals = points.reduce(
      (sum, point) => [sum[0] + Number(point[0]), sum[1] + Number(point[1])],
      [0, 0],
    );
    return [totals[0] / points.length, totals[1] / points.length];
  }

  function canonicalLocation(value) {
    const parsed = parseLocation(value);
    return parsed ? `${roundCoordinate(parsed[0])},${roundCoordinate(parsed[1])}` : "missing";
  }

  function roundCoordinate(value) {
    return Number(Number(value).toFixed(6));
  }

  function fnv1a32(value) {
    let hash = 0x811c9dc5;
    for (let index = 0; index < value.length; index += 1) {
      hash ^= value.charCodeAt(index);
      hash = Math.imul(hash, 0x01000193);
    }
    return (hash >>> 0).toString(16).padStart(8, "0");
  }

  function uniqueBy(items, getKey) {
    const seen = new Set();
    return items.filter((item) => {
      const key = getKey(item);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
  }

  function escapeHtml(value) {
    return String(value ?? "").replace(/[&<>'"]/g, (character) => ({
      "&": "&amp;",
      "<": "&lt;",
      ">": "&gt;",
      "'": "&#39;",
      '"': "&quot;",
    })[character]);
  }

  function safeError(error) {
    return error instanceof Error ? error.message : String(error || "未知错误");
  }

  function geometryEndpointForExport(endpoint) {
    return {
      poiId: endpoint?.poiId || null,
      location: canonicalLocation(endpoint?.location),
    };
  }

  function buildRouteGeometryExport() {
    const generatedAt = new Date().toISOString();
    const items = {};
    const missingRouteKeys = [];
    let totalPoints = 0;

    for (const [routeKey, route] of state.routeRegistry) {
      if (!isValidGeometryPath(route.geometryPath)) {
        missingRouteKeys.push(routeKey);
        continue;
      }

      const path = normalizeGeometryPath(route.geometryPath);
      totalPoints += path.length;
      items[routeKey] = {
        routeKey,
        segmentId: route.segmentId,
        geometryIdentity: geometryIdentity(route),
        geometryCacheVersion: GEOMETRY_CACHE_VERSION,
        drivingPolicy: DRIVING_POLICY_NAME,
        origin: geometryEndpointForExport(route.origin),
        destination: geometryEndpointForExport(route.destination),
        waypoints: (route.waypoints || []).map(geometryEndpointForExport),
        capturedAt: route.geometryCapturedAt || generatedAt,
        source: { ...ROUTE_GEOMETRY_SOURCE },
        pointCount: path.length,
        path,
      };
    }

    const expectedDrivingRoutes = state.routeRegistry.size;
    const routesWithGeometry = Object.keys(items).length;
    return {
      schemaVersion: ROUTE_GEOMETRY_SCHEMA_VERSION,
      geometryCacheVersion: GEOMETRY_CACHE_VERSION,
      routeCachePath: DATA_URLS.routes,
      drivingPolicy: DRIVING_POLICY_NAME,
      coordinateOrder: "longitude,latitude",
      source: { ...ROUTE_GEOMETRY_SOURCE, noFallbackGeometry: true },
      generatedAt,
      statistics: {
        expectedDrivingRoutes,
        routesWithGeometry,
        missingRoutes: missingRouteKeys.length,
        totalPoints,
        complete: routesWithGeometry === expectedDrivingRoutes,
      },
      missingRouteKeys,
      items,
    };
  }

  function exportRouteGeometry(options = {}) {
    const download = options.download === true;
    const requireComplete = options.requireComplete ?? download;
    const exported = buildRouteGeometryExport();
    if (requireComplete && !exported.statistics.complete) {
      throw new Error(
        `geometry 尚未全部就绪：${exported.statistics.routesWithGeometry}/${exported.statistics.expectedDrivingRoutes}；缺少 ${exported.statistics.missingRoutes} 条`,
      );
    }
    if (download) downloadJson("route-geometry.json", exported);
    return exported;
  }

  function downloadJson(filename, value) {
    const json = JSON.stringify(value, null, 2).replace(
      /\[\n\s+(-?\d+(?:\.\d+)?),\n\s+(-?\d+(?:\.\d+)?)\n\s+\]/g,
      "[$1, $2]",
    );
    const blob = new Blob([`${json}\n`], { type: "application/json;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = filename;
    anchor.hidden = true;
    document.body.appendChild(anchor);
    anchor.click();
    anchor.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 0);
  }

  function getGeometryStatus() {
    const exported = buildRouteGeometryExport();
    return {
      ...exported.statistics,
      sourceCounts: countGeometrySources([...state.routeRegistry.values()]),
      drivingRequestCount: state.drivingRequestCount,
      missingSegmentIds: exported.missingRouteKeys.map((key) => state.routeRegistry.get(key)?.segmentId || key),
    };
  }

  function exposeDeveloperApi() {
    const api = Object.freeze({
      getGeometryStatus,
      exportRouteGeometry,
      downloadRouteGeometry() {
        return exportRouteGeometry({ download: true, requireComplete: true });
      },
    });
    Object.defineProperty(window, "RoadbookDev", {
      value: api,
      configurable: true,
    });
  }

  function ensureDrivingPlugin() {
    if (state.AMap?.Driving) return Promise.resolve();
    if (state.drivingPluginPromise) return state.drivingPluginPromise;

    state.drivingPluginPromise = new Promise((resolve, reject) => {
      if (!state.AMap?.plugin) {
        reject(new Error("高德 Driving 插件加载能力不可用"));
        return;
      }

      const timeoutId = window.setTimeout(() => {
        reject(new Error("高德 Driving 插件加载超时"));
      }, 15000);

      try {
        state.AMap.plugin(["AMap.Driving"], () => {
          window.clearTimeout(timeoutId);
          if (state.AMap?.Driving) resolve();
          else reject(new Error("高德 Driving 插件加载完成，但 AMap.Driving 不可用"));
        });
      } catch (error) {
        window.clearTimeout(timeoutId);
        reject(error);
      }
    }).catch((error) => {
      state.drivingPluginPromise = null;
      throw error;
    });

    return state.drivingPluginPromise;
  }

  function buildTestSnapshot() {
    const routes = [...state.routeRegistry.values()];
    const markers = [...state.markerRegistry.values()];
    const displayContext = state.selectedDay === null
      ? null
      : getDayDisplayContext(state.selectedDay);
    const displayedRouteKeys = displayContext
      ? [...displayContext.routeKeys]
      : routes.map((route) => route.key);
    const displayedPoiKeys = displayContext
      ? [...displayContext.markerPoiKeys]
      : [...state.poiRegistry.keys()];
    const poiCountsByCategory = Object.fromEntries(
      Object.keys(MARKER_META).map((category) => [
        category,
        [...state.poiRegistry.values()].filter((poi) => poi.category === category).length,
      ]),
    );
    const poiCategories = Object.fromEntries(
      [...state.poiRegistry].map(([key, poi]) => [key, poi.category]),
    );
    const visibleRouteVisualCertainties = Object.fromEntries(
      routes
        .filter((route) => route.visualVisible)
        .map((route) => [route.segmentId || route.key, route.visualStyle?.certainty || null]),
    );
    const visibleMarkerCountsByCategory = Object.fromEntries(
      Object.keys(OVERVIEW_MARKER_MIN_ZOOM).map((category) => [
        category,
        markers.filter((entry) => entry.visible && entry.poi.category === category).length,
      ]),
    );
    const mapCenter = normalizeLngLat(state.map?.getCenter?.());
    const selectedBranch = state.selectedDay === null
      ? null
      : getDayDisplayContext(state.selectedDay).branch?.id || null;
    return {
      dataReady: state.dataReady,
      dataSource: state.dataSource,
      mapReady: state.mapReady,
      selectedDay: state.selectedDay,
      selectedBranch,
      selectedBranchByDay: Object.fromEntries(state.selectedBranchByDay),
      displayedRouteCount: displayedRouteKeys.length,
      displayedRouteKeys,
      displayedPoiCount: displayedPoiKeys.length,
      displayedPoiKeys,
      dayCount: state.itinerary?.days?.length || 0,
      poiCount: state.poiRegistry.size,
      poiCountsByCategory,
      poiCategories,
      routeUsageRouteCount: state.routeUsageRegistry.size,
      coordinatePoiCount: state.coordinateRegistry.size,
      routeGeometryItemCount: Object.keys(state.routeGeometryCache?.items || {}).length,
      markerCount: state.markerRegistry.size,
      visibleMarkerCount: markers.filter((entry) => entry.visible).length,
      activeMarkerCount: markers.filter((entry) => entry.active).length,
      highlightedMarkerCount: markers.filter((entry) => entry.highlighted).length,
      visibleMarkerCountsByCategory,
      overviewMarkerMinZoom: { ...OVERVIEW_MARKER_MIN_ZOOM },
      routeCount: routes.length,
      drivingOverlayCount: routes.filter((route) => Boolean(route.overlay)).length,
      visibleDrivingRouteCount: routes.filter((route) => route.visualVisible).length,
      conditionalVisibleDrivingRouteCount: routes.filter(
        (route) => route.visualVisible && route.visualStyle?.certainty === "conditional",
      ).length,
      visibleRouteVisualCertainties,
      drivingRoutesWithDirectionCount: routes.filter(
        (route) => route.visualVisible && route.directionVisible,
      ).length,
      schematicOverlayCount: state.schematicRegistry.size,
      visibleSchematicOverlayCount: [...state.schematicRegistry.values()].filter(
        (schematic) => schematic.visualVisible,
      ).length,
      visibleSchematicSegmentIds: [...state.schematicRegistry.values()]
        .filter((schematic) => schematic.visualVisible)
        .map((schematic) => schematic.segmentId),
      visibleSchematicModes: [...state.schematicRegistry.values()]
        .filter((schematic) => schematic.visualVisible)
        .map((schematic) => schematic.mode),
      routeStates: countRouteStates(routes),
      geometrySources: countGeometrySources(routes),
      activeRequests: state.activeRequests,
      drivingRequestCount: state.drivingRequestCount,
      queueLength: state.queue.length,
      localCacheAvailable: state.storageAvailable,
      uiStorageAvailable: state.uiStorageAvailable,
      branchStorageAvailable: state.branchStorageAvailable,
      desktopView: state.ui.desktopView,
      mobileView: state.ui.mobileView,
      sidebarWidth: state.ui.sidebarWidth,
      textSize: state.ui.textSize,
      mapStyle: state.ui.mapStyle,
      mapStyleUri: MAP_STYLE_META[state.ui.mapStyle].uri,
      mapZoom: Number(state.map?.getZoom?.()) || null,
      mapCenter,
      routeStatusState: state.routeStatusState,
      routeStatusVisible: state.routeStatusVisible,
      mobileControlsOpen: state.mobileControlsOpen,
      amapScaleAttached: state.mapControls.scaleAttached,
      amapToolBarAttached: state.mapControls.toolBarAttached,
      dayNavCanScrollLeft: state.dayNavCanScrollLeft,
      dayNavCanScrollRight: state.dayNavCanScrollRight,
      isMobileLayout: state.ui.isMobileLayout,
      resizing: state.ui.resizing,
    };
  }

  function updateTestSnapshotDataset() {
    if (!state.dataReady) return;
    dom.appShell.dataset.testSnapshot = JSON.stringify(buildTestSnapshot());
  }

  function updateDiagnosticDatasets() {
    updateTestSnapshotDataset();
    dom.appShell.dataset.geometryStatus = JSON.stringify(getGeometryStatus());
  }

  function exposeTestSnapshot() {
    const api = Object.freeze({
      getSnapshot: buildTestSnapshot,
      selectDay(day) {
        selectDay(day == null ? "overview" : day);
      },
      retryFailed() {
        retryRelevantFailedRoutes();
      },
      setDesktopView,
      setMobileView,
      setTextSize,
      setMapStyle,
      setDayBranch(dayNumber, branchId) {
        const selected = setDayBranch(dayNumber, branchId);
        if (!selected) throw new Error(`D${dayNumber} 不支持方案：${branchId}`);
        return selected;
      },
      getRouteVisualCertainty(routeKey, day = state.selectedDay) {
        const route = state.routeRegistry.get(routeKey);
        if (!route) throw new Error(`未知路线：${routeKey}`);
        return getRouteVisualCertainty(route, day);
      },
      getRouteUsages(routeKey) {
        return (state.routeUsageRegistry.get(routeKey) || []).map((usage) => ({ ...usage }));
      },
      setRouteStatusForTest(status) {
        const testStatuses = {
          loading: ["loading", "测试：道路加载中", "此状态应持续显示", false],
          warning: ["warning", "测试：部分道路加载失败", "此状态应持续显示", true],
          complete: ["complete", "测试：道路已就绪", "此状态应自动隐藏", false],
        };
        if (!Object.hasOwn(testStatuses, status)) throw new Error(`不支持的测试状态：${status}`);
        const [kind, title, detail, retry] = testStatuses[status];
        setRouteStatus(kind, title, detail, { retry });
      },
      refreshRouteStatus() {
        updateRouteStatus();
      },
      setSidebarWidth(width) {
        return setSidebarWidth(width, { persist: true, notifyMap: true });
      },
    });
    Object.defineProperty(window, "__ROADBOOK_TEST__", {
      value: api,
      configurable: true,
    });
    updateDiagnosticDatasets();
  }
})();
