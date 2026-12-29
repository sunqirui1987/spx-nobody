package main

import (
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os/exec"
	"runtime"
)

func main() {
	dir := flag.String("dir", ".builds/web", "directory containing the Web build")
	open := flag.Bool("open", false, "open the default browser")
	flag.Parse()

	listener, err := net.Listen("tcp", "127.0.0.1:8787")
	if err != nil {
		log.Fatal(err)
	}
	url := "http://" + listener.Addr().String() + "/"
	fmt.Println(url)
	if *open {
		go func() {
			if err := openBrowser(url); err != nil {
				log.Printf("opening the default browser: %v", err)
			}
		}()
	}
	log.Fatal(http.Serve(listener, http.FileServer(http.Dir(*dir))))
}

func openBrowser(url string) error {
	switch runtime.GOOS {
	case "darwin":
		return exec.Command("open", url).Run()
	case "windows":
		return exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Run()
	default:
		return exec.Command("xdg-open", url).Run()
	}
}
