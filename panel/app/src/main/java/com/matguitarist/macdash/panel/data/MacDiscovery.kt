package com.matguitarist.macdash.panel.data

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.net.Inet4Address

data class DiscoveredMac(val name: String, val host: String, val port: Int)

/**
 * Finds MacDash agents on the local network via Bonjour (`_macdash._tcp`).
 * NsdManager only resolves one service at a time on older Android versions,
 * so resolves are queued.
 */
class MacDiscovery(context: Context) {
    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val wifiManager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    private val _macs = MutableStateFlow<List<DiscoveredMac>>(emptyList())
    val macs: StateFlow<List<DiscoveredMac>> = _macs.asStateFlow()

    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private val pendingResolves = ArrayDeque<NsdServiceInfo>()
    private var isResolving = false

    fun start() {
        if (discoveryListener != null) return

        // Some phones drop multicast packets unless an app holds this lock.
        multicastLock = wifiManager.createMulticastLock("macdash-discovery").apply {
            setReferenceCounted(false)
            acquire()
        }

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) = Unit
            override fun onDiscoveryStopped(serviceType: String) = Unit
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) = stop()
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit

            override fun onServiceFound(service: NsdServiceInfo) = enqueueResolve(service)

            override fun onServiceLost(service: NsdServiceInfo) {
                _macs.update { list -> list.filterNot { it.name == service.serviceName } }
            }
        }
        discoveryListener = listener
        nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stop() {
        discoveryListener?.let { runCatching { nsdManager.stopServiceDiscovery(it) } }
        discoveryListener = null
        multicastLock?.release()
        multicastLock = null
        synchronized(pendingResolves) {
            pendingResolves.clear()
            isResolving = false
        }
    }

    private fun enqueueResolve(service: NsdServiceInfo) {
        synchronized(pendingResolves) {
            pendingResolves.addLast(service)
            if (isResolving) return
            isResolving = true
        }
        resolveNext()
    }

    private fun resolveNext() {
        val next = synchronized(pendingResolves) {
            pendingResolves.removeFirstOrNull().also { if (it == null) isResolving = false }
        } ?: return

        @Suppress("DEPRECATION") // replacement needs API 34; this works on all versions
        nsdManager.resolveService(next, object : NsdManager.ResolveListener {
            override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) = resolveNext()

            override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                @Suppress("DEPRECATION")
                val address = serviceInfo.host
                // Prefer IPv4: link-local IPv6 needs a scope ID that URLs handle poorly.
                if (address is Inet4Address) {
                    val mac = DiscoveredMac(serviceInfo.serviceName, address.hostAddress ?: "", serviceInfo.port)
                    _macs.update { list -> list.filterNot { it.name == mac.name } + mac }
                }
                resolveNext()
            }
        })
    }

    companion object {
        const val SERVICE_TYPE = "_macdash._tcp"
    }
}
